import Photos
import SwiftUI
import UIKit

/// Interactive photo pile + action bar on the plain screen background.
///
/// - Cards behind lie in a loose, slightly rotated pile and straighten up as they rise.
/// - Drag left / right / up / down: the card turns, takes a flat tint and a stamp.
/// - Release past the threshold (or flick) to throw; buttons throw programmatically;
///   undo brings the last card back from the side it left.
/// - `style` sets what each direction means; `caption` adds a line under each button
///   (and under the stamp), e.g. how much space the action frees.
/// - `onSwipe`, `onUndo` and `caption` speak the screen's intent (`.left` = delete…), not
///   where the finger went: a custom layout (`SwipeDeckStyle.customized()`) stays inside the deck.
/// - The accessory adds actions to the card corner or, with a trash button, the toolbar menu.
///   `media` is layered over each card's photo (e.g. a playing video).
struct SwipeDeck<Item: Identifiable, Accessory: View, Media: View>: View {
    /// Keep only the visible pile, top card first.
    private let visible: [Item]
    var style: SwipeDeckStyle
    let load: (Item, CGSize) async -> SwipeCardContent?
    let onSwipe: (Item, SwipeDirection) -> Void
    var canUndo: Bool
    var onUndo: () -> SwipeDirection?
    var caption: ((Item, SwipeDirection) -> String?)?
    let accessory: (Item, SwipeCardContent?) -> Accessory
    /// Item, its content, and whether it's the top card.
    let media: (Item, SwipeCardContent?, Bool) -> Media
    /// «Спрятать» on the top card: moves it into the vault and out of the pile.
    var vault: SwipeVaultAction<Item>?
    /// Swipes that ask first (the album sheet, the share sheet): the card waits until the answer.
    var confirms: [SwipeConfirmAction<Item>]
    /// The photo deck pairs trash with undo and moves all corner actions into one menu.
    let trashButton: SwipeTrashButton?
    /// Sits above the cards and dims together with them while the «…» menu is open.
    var header: AnyView?
    private var isMinimal: Bool { trashButton != nil }

    init(
        items: [Item],
        style: SwipeDeckStyle = .photos,
        load: @escaping (Item, CGSize) async -> SwipeCardContent?,
        onSwipe: @escaping (Item, SwipeDirection) -> Void,
        canUndo: Bool = false,
        onUndo: @escaping () -> SwipeDirection? = { nil },
        caption: ((Item, SwipeDirection) -> String?)? = nil,
        vault: SwipeVaultAction<Item>? = nil,
        confirms: [SwipeConfirmAction<Item>] = [],
        trashButton: SwipeTrashButton? = nil,
        header: AnyView? = nil,
        @ViewBuilder accessory: @escaping (Item, SwipeCardContent?) -> Accessory,
        @ViewBuilder media: @escaping (Item, SwipeCardContent?, Bool) -> Media
    ) {
        self.visible = items.count <= Self.depthCount ? items : Array(items.prefix(Self.depthCount))
        self.style = style
        self.load = load
        self.onSwipe = onSwipe
        self.canUndo = canUndo
        self.onUndo = onUndo
        self.caption = caption
        self.accessory = accessory
        self.media = media
        self.vault = vault
        self.confirms = confirms
        self.trashButton = trashButton
        self.header = header
    }

    /// Baked cards for the visible pile plus the last couple thrown (instant undo).
    @State private var contents: [Item.ID: SwipeCardContent] = [:]
    /// Cards whose photo couldn't be loaded.
    @State private var failed: Set<Item.ID> = []
    /// Most recently thrown cards, kept in `contents` so undo doesn't reload them.
    @State private var recentlyLeft: [Item.ID] = []
    @State private var drag: CGSize = .zero
    @State private var deckSize: CGSize = .zero
    /// Thrown cards still on their way off screen. They're already out of `visible`, so the next
    /// card is live — and swipeable — the instant one is thrown.
    @State private var flying: [FlyingCard] = []
    /// UIKit lifts the whole top card above the screen for the duration of a pinch.
    @State private var liftedID: Item.ID?
    @State private var pendingReturn: SwipeDirection?
    /// Where recent cards actually flew: a share ends as a keep but left by its own side,
    /// so undo brings it back from there.
    @State private var thrownFrom: [(id: Item.ID, direction: SwipeDirection)] = []
    @State private var armed: SwipeDirection?
    @State private var dealt = false
    /// The one-time "not deleted yet" snackbar, while it's up.
    @State private var trashHint: SwipeTrashHint?
    /// The snackbar floats just above the buttons.
    @State private var actionBarHeight: CGFloat = 0
    /// The «…» drop-down of the minimal (photo) deck.
    @State private var isMenuOpen = false
    /// The card whose «Спрятать» is in progress (export, system prompt).
    @State private var hidingID: Item.ID?
    /// The card waiting on `confirm` (its sheet is up).
    @State private var askingID: Item.ID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    /// The first-run guide is up: cards wait off screen until it's dismissed.
    @Environment(\.swipeDealHeld) private var dealHeld

    static var depthCount: Int { 4 }
    /// How many thrown cards stay baked in memory for undo.
    private let undoCacheCount = 2
    /// How many throws `thrownFrom` remembers.
    private static var thrownMemory: Int { 30 }
    /// How far each card behind peeks out above the one in front.
    private var peek: CGFloat { isMinimal ? 0 : 12 }
    private var haptics: DSHaptics { .shared }

    private var horizontalThreshold: CGFloat { max(90, deckSize.width * 0.3) }
    private var verticalThreshold: CGFloat { max(110, deckSize.height * 0.22) }
    private var dragDirection: SwipeDirection? { direction(for: drag) }
    private var progress: CGFloat { progress(for: drag) }
    /// Every card has the same frame: the deck minus room for the pile peeking above.
    private var cardSize: CGSize {
        CGSize(width: deckSize.width, height: max(0, deckSize.height - peek * 2))
    }

    /// Up / down win only when the drag is clearly vertical.
    private func direction(for translation: CGSize) -> SwipeDirection? {
        if style.allowsVertical, abs(translation.height) > 8, abs(translation.height) > abs(translation.width) * 1.2 {
            return translation.height < 0 ? .up : .down
        }
        if translation.width < -2 { return .left }
        if translation.width > 2 { return .right }
        return nil
    }

    private func progress(for translation: CGSize) -> CGFloat {
        switch direction(for: translation) {
        case .up, .down: min(1, abs(translation.height) / verticalThreshold)
        case .left, .right: min(1, abs(translation.width) / horizontalThreshold)
        case nil: 0
        }
    }

    var body: some View {
        VStack(spacing: isMinimal ? DS.Spacing.m : DS.Spacing.xl) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    ForEach(Array(visible.enumerated()).reversed(), id: \.element.id) { depth, item in
                        card(item, depth: depth)
                            // Leave room above for the cards peeking out behind.
                            .frame(height: max(0, geo.size.height - peek * 2))
                            // One load per card for as long as it stays in the pile —
                            // swipes don't restart (or duplicate) the loads of cards behind.
                            .task(id: LoadKey(id: item.id, size: cardSize)) {
                                await loadContent(for: item)
                            }
                            // A thrown card leaves through `flying`, so its pile copy just goes.
                            .transition(.identity)
                    }

                    ForEach(flying) { card in
                        flyingCard(card)
                            .frame(height: max(0, geo.size.height - peek * 2))
                            .transition(.identity)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .onAppear { deckSize = geo.size }
                .onChange(of: geo.size) { _, size in deckSize = size }
                // The guide just went away: deal now if the top card is ready, else on load.
                .onChange(of: dealHeld) { _, held in
                    guard !held, let top = visible.first,
                          contents[top.id] != nil || failed.contains(top.id) else { return }
                    deal()
                }
            }
            // A card dragged down slides over the action bar, not under it.
            .zIndex(1)

            actionBar
                .allowsHitTesting(liftedID == nil)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { actionBarHeight = $0 }
        }
        .toolbar {
            if isMinimal, let top = visible.first {
                ToolbarItem(placement: .topBarTrailing) {
                    DSMoreButton(isOpen: isMenuOpen, isBusy: hidingID != nil) {
                        setMenu(open: !isMenuOpen)
                    }
                    .disabled(hidingID != nil || askingID != nil || liftedID != nil || drag != .zero)
                }
            }
        }
        .overlay(alignment: .bottom) { trashHintLayer }
        .padding(.horizontal, DS.Spacing.l)
        .padding(.vertical, DS.Spacing.s)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .overlay(alignment: .topTrailing) { menuLayer }
        .onChange(of: visible.first?.id) { _, _ in
            liftedID = nil
            isMenuOpen = false
            flyBackIfNeeded()
        }
        .onChange(of: visible.map(\.id)) { old, new in pruneContents(old: old, new: new) }
    }

    // MARK: Menu

    private func setMenu(open: Bool) {
        withAnimation(DS.Motion.standard) { isMenuOpen = open }
    }

    /// The «…» drop-down: vault, then the screen's actions for the top card.
    /// Stays mounted while closed, so a share sheet opened from it outlives the panel.
    @ViewBuilder
    private var menuLayer: some View {
        if isMinimal, let top = visible.first {
            ZStack(alignment: .topTrailing) {
                if isMenuOpen {
                    Rectangle()
                        .fill(DS.Palette.scrim)
                        .ignoresSafeArea()
                        .onTapGesture { setMenu(open: false) }
                        .transition(.opacity)
                        .accessibilityLabel("Close")
                        .accessibilityAddTraits(.isButton)
                }

                DSActionMenuPanel {
                    if vault != nil, !VaultLock.shared.isHidden {
                        Button { hideTop(top) } label: {
                            DSMenuLabel(title: String(localized: "Hide in Vault"), glyph: .lock, swatch: .vault)
                        }
                    }
                    accessory(top, contents[top.id])
                }
                .environment(\.dsMenuDismiss) { setMenu(open: false) }
                .padding(.top, DS.Spacing.xs)
                .padding(.trailing, DS.Spacing.s)
                .scaleEffect(isMenuOpen ? 1 : 0.88, anchor: .topTrailing)
                .opacity(isMenuOpen ? 1 : 0)
                .allowsHitTesting(isMenuOpen)
                .accessibilityHidden(!isMenuOpen)
            }
        }
    }

    // MARK: Card

    @ViewBuilder
    private func card(_ item: Item, depth: Int) -> some View {
        let isTop = depth == 0
        // Cards behind move one step forward as the top card is dragged away.
        let level = isTop ? 0 : max(0, CGFloat(depth) - progress)
        // 0 once a card reaches the top — it straightens out of the pile.
        let settle = min(1, level)
        let pile = isMinimal ? (angle: 0.0, x: CGFloat.zero) : pileOffset(for: item.id)
        let visibleDepth: CGFloat = isMinimal ? 2 : CGFloat(Self.depthCount - 1)
        let opacity = min(1, max(0, visibleDepth - level))
        let dealDelay = Double(Self.depthCount - 1 - depth) * 0.08

        let decision = isTop ? dragDirection : nil
        let zoomAsset = isTop ? contents[item.id]?.zoomAsset : nil

        SwipeCardView(
            content: contents[item.id],
            style: style,
            compactCaption: isMinimal,
            decision: decision,
            decisionDetail: decision.flatMap { style.speaksIntent(at: $0) ? caption?(item, style.intent(of: $0)) : nil },
            progress: isTop ? progress : 0,
            isArmed: isTop && armed != nil,
            // Plain overlay instead of `.brightness`, which is a live color filter.
            dimming: 0.16 * level,
            isUnavailable: failed.contains(item.id)
        ) {
            if let zoomAsset, let content = contents[item.id] {
                SwipePhotoZoom(
                    asset: zoomAsset,
                    artwork: content.image,
                    onDrag: updateDrag,
                    onEnd: finishDrag,
                    onCancel: cancelDrag,
                    onLift: { lifted in
                        liftedID = lifted ? item.id : nil
                    }
                )
                .transition(.identity)
            } else {
                media(item, contents[item.id], isTop)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(isTop ? style.cardHint : "")
        .accessibilityAction(named: style.left.accessibilityLabel) { throwTop(.left) }
        .accessibilityAction(named: style.right.accessibilityLabel) { throwTop(.right) }
        .accessibilityActions {
            if style.allowsVertical {
                Button(style.up.accessibilityLabel) { throwTop(.up) }
                Button(style.down.accessibilityLabel) { throwTop(.down) }
            }
        }
        .overlay(alignment: .topTrailing) {
            // Corner controls leave the moment the card moves, not halfway.
            if !isMinimal && isTop && drag == .zero {
                accessory(item, contents[item.id])
                    .padding(DS.Spacing.s)
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .overlay(alignment: .topLeading) {
            // A hidden vault leaves no trace on the cards either.
            if !isMinimal && isTop && drag == .zero, vault != nil, !VaultLock.shared.isHidden {
                SwipeHideButton(isBusy: hidingID == item.id) { hideTop(item) }
                    .padding(DS.Spacing.s)
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .scaleEffect(1 - 0.05 * level, anchor: .top)
        .rotationEffect(.degrees(pile.angle * Double(settle)))
        .offset(x: pile.x * settle, y: -peek * level)
        .opacity(liftedID == item.id ? 0 : Double(opacity))
        // Deal-in: cards fly up from below one after another.
        .offset(y: dealt ? 0 : deckSize.height + 160 + CGFloat(depth) * 50)
        .rotationEffect(.degrees(dealt ? 0 : pile.angle * 4))
        .animation(.spring(response: 0.75, dampingFraction: 0.78).delay(dealDelay), value: dealt)
        // Interactive drag (top card only).
        .offset(isTop ? drag : .zero)
        .rotationEffect(.degrees(isTop ? Double(drag.width / 16) : 0), anchor: .bottom)
        .rotation3DEffect(
            .degrees(isTop && !reduceMotion ? Double(drag.width / 28) : 0),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.45
        )
        .zIndex(Double(Self.depthCount - depth))
        .allowsHitTesting(isTop && hidingID == nil && askingID == nil)
        .gesture(dragGesture, isEnabled: isTop && zoomAsset == nil)
        .accessibilityHidden(!isTop)
    }

    /// Stable per-photo "messy pile" rotation and shift.
    private func pileOffset(for id: Item.ID) -> (angle: Double, x: CGFloat) {
        var hasher = Hasher()
        hasher.combine(id)
        let bits = UInt(bitPattern: hasher.finalize())
        let unit = Double(bits % 1_000) / 1_000
        let sign: Double = (bits >> 12) & 1 == 0 ? -1 : 1
        let angle = sign * (2 + unit * 2.5)
        return (angle, CGFloat(angle) * 1.2)
    }

    // MARK: Gesture

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { updateDrag($0.translation) }
            .onEnded { finishDrag($0.translation, $0.predictedEndTranslation) }
    }

    private func updateDrag(_ translation: CGSize) {
        guard liftedID == nil else { return }
        drag = translation
        let newArmed = progress(for: translation) >= 1 ? direction(for: translation) : nil
        if newArmed != armed { armed = newArmed }
    }

    private func cancelDrag() {
        armed = nil
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) {
            drag = .zero
        }
    }

    private func finishDrag(_ translation: CGSize, _ predicted: CGSize) {
        guard liftedID == nil else { return }
        let current = direction(for: translation)

        var target: SwipeDirection? = progress(for: translation) >= 1 ? current : nil
        if target == nil, let current {
            // Flicks count even if the finger didn't travel far.
            switch current {
            case .up, .down:
                if predicted.height * current.verticalSign > deckSize.height * 0.8 { target = current }
            case .left, .right:
                if abs(predicted.width) > deckSize.width * 0.9, (predicted.width < 0) == (translation.width < 0) {
                    target = current
                }
            }
        }

        if let target {
            throwTop(target, velocity: predicted)
        } else {
            cancelDrag()
        }
    }

    // MARK: Actions

    /// Off-screen position for a card leaving (or returning) in `direction`.
    private func offscreen(_ direction: SwipeDirection, scale: CGFloat) -> CGSize {
        let width = max(deckSize.width, 300)
        let height = max(deckSize.height, 500)
        switch direction {
        case .left, .right:
            return CGSize(width: direction.sign * width * scale, height: drag.height)
        case .up, .down:
            return CGSize(width: drag.width, height: direction.verticalSign * height * scale)
        }
    }

    /// `direction` is where the card flies; the screen hears what it means (`style.intent`).
    /// A swipe that asks first (`confirms`) waits for the answer instead.
    private func throwTop(_ direction: SwipeDirection, velocity: CGSize = .zero) {
        guard let item = visible.first, askingID == nil, liftedID == nil else { return }
        let action = style.gestures.action(for: direction)
        if let confirm = confirms.first(where: { $0.action == action }) {
            ask(confirm, about: item, then: direction)
        } else {
            commitThrow(item, direction, velocity: velocity)
        }
    }

    /// A button for an action no swipe carries (video compress while «Поделиться» sits on
    /// the swipe down): the card leaves by that action's own side, with its own stamp.
    private func throwOffBoard(_ intent: SwipeDirection) {
        guard let item = visible.first, askingID == nil, liftedID == nil else { return }
        commitThrow(item, intent, velocity: .zero, intent: intent, look: SwipeAction(intent: intent).style)
    }

    /// The card settles back to the middle while the screen asks (the sheet rises over the
    /// pile); a yes throws it from there, a no leaves it on top as if nothing happened.
    private func ask(_ confirm: SwipeConfirmAction<Item>, about item: Item, then direction: SwipeDirection) {
        armed = nil
        askingID = item.id
        haptics.play(.tap)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            drag = .zero
        }
        Task {
            let confirmed = await confirm.ask(item)
            askingID = nil
            guard confirmed, visible.first?.id == item.id else { return }
            commitThrow(item, direction, velocity: .zero)
        }
    }

    /// `intent` and `look` are for a card leaving by a side that carries another action.
    private func commitThrow(
        _ item: Item,
        _ direction: SwipeDirection,
        velocity: CGSize,
        intent: SwipeDirection? = nil,
        look: SwipeActionStyle? = nil
    ) {
        armed = nil
        let intent = intent ?? style.intent(of: direction)
        let speaksIntent = look != nil || style.speaksIntent(at: direction)
        thrownFrom = Array((thrownFrom.filter { $0.id != item.id } + [(item.id, direction)]).suffix(Self.thrownMemory))
        switch intent {
        case .left: haptics.play(.swipeDelete)
        case .right: haptics.play(.swipeKeep)
        case .up, .down: haptics.play(.swipeSave)
        }

        var target = offscreen(direction, scale: 1.5)
        switch direction {
        case .left, .right: target.height += velocity.height * 0.3
        case .up, .down: target.width += velocity.width * 0.2
        }

        // The card hands over to a flying copy right where the finger left it…
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            flying.append(FlyingCard(
                item: item,
                content: contents[item.id],
                direction: direction,
                detail: speaksIntent ? caption?(item, intent) : nil,
                start: drag,
                target: target,
                look: look
            ))
        }
        // …and the swipe is committed at once: the pile steps forward and the next card is
        // live while the thrown one is still in the air.
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            onSwipe(item, intent)
            drag = .zero
        }
        if intent == .left { offerTrashHint() }
    }

    /// «Спрятать»: the screen moves the item into the vault (setup, export, system prompt);
    /// once that's done the card sinks into the corner and the pile steps forward.
    private func hideTop(_ item: Item) {
        guard let vault, hidingID == nil, visible.first?.id == item.id else { return }
        haptics.play(.tap)
        hidingID = item.id
        Task {
            let hidden = await vault.hide(item)
            hidingID = nil
            guard hidden, visible.first?.id == item.id else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                flying.append(FlyingCard(
                    item: item,
                    content: contents[item.id],
                    direction: .up,
                    detail: nil,
                    start: .zero,
                    target: CGSize(width: -deckSize.width * 0.02, height: -deckSize.height * 0.02),
                    intoVault: true
                ))
            }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                vault.commit(item)
            }
        }
    }

    /// Starts a thrown card's flight; it's dropped once it's off screen.
    private func launch(_ card: FlyingCard) {
        guard let index = flying.firstIndex(where: { $0.id == card.id }), !flying[index].launched else { return }
        withAnimation(card.intoVault ? .spring(response: 0.62, dampingFraction: 0.86) : .spring(response: 0.42, dampingFraction: 0.9)) {
            flying[index].launched = true
        } completion: {
            flying.removeAll { $0.id == card.id }
        }
    }

    // MARK: Flying cards

    private struct FlyingCard: Identifiable {
        let id = UUID()
        let item: Item
        let content: SwipeCardContent?
        let direction: SwipeDirection
        let detail: String?
        let start: CGSize
        let target: CGSize
        /// Stamp for a card leaving by a side that carries another action.
        var look: SwipeActionStyle? = nil
        /// Sinks into the «Спрятать» corner instead of flying off: no stamp, shrinks and fades.
        var intoVault = false
        var launched = false

        var offset: CGSize { launched ? target : start }
    }

    /// Same look and motion as the top card being dragged, frozen on its decision.
    private func flyingCard(_ card: FlyingCard) -> some View {
        let offset = card.offset
        var cardStyle = style
        if let look = card.look { cardStyle[card.direction] = look }
        return SwipeCardView(
            content: card.content,
            style: cardStyle,
            compactCaption: isMinimal,
            decision: card.intoVault ? nil : card.direction,
            decisionDetail: card.intoVault ? nil : card.detail,
            progress: card.intoVault ? 0 : progress(for: offset),
            isArmed: false,
            isUnavailable: card.content == nil
        ) {
            media(card.item, card.content, false)
        }
        .overlay {
            if card.intoVault {
                // The padlock closes over the photo as it sinks into the vault.
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                        .fill(DS.Swatch.vault.fill)
                        .opacity(card.launched ? 1 : 0)
                    VaultEmblem(size: 96)
                        .scaleEffect(card.launched ? 1.6 : 0.6)
                        .opacity(card.launched ? 1 : 0)
                }
            }
        }
        .scaleEffect(card.intoVault && card.launched ? 0.06 : 1, anchor: .topLeading)
        .opacity(card.intoVault && card.launched ? 0 : 1)
        .offset(offset)
        .rotationEffect(.degrees(Double(offset.width / 16)), anchor: .bottom)
        .rotation3DEffect(
            .degrees(reduceMotion ? 0 : Double(offset.width / 28)),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.45
        )
        .zIndex(Double(Self.depthCount + 1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { launch(card) }
    }

    private func undo() {
        guard let intent = onUndo() else { return }
        // Undo is what the hint was pointing at: it has done its job.
        hideTrashHint()
        // The card coming back replaces its copy still flying away.
        flying.removeAll()
        haptics.play(.swipeUndo)
        pendingReturn = style.direction(for: intent) ?? intent
    }

    /// After undo the restored card appears off-screen on the side it left from and springs back.
    private func flyBackIfNeeded() {
        guard var direction = pendingReturn else { return }
        pendingReturn = nil
        if let id = visible.first?.id, let index = thrownFrom.lastIndex(where: { $0.id == id }) {
            direction = thrownFrom.remove(at: index).direction
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            drag = .zero
            var start = offscreen(direction, scale: 1.3)
            if !direction.isVertical { start.height = -40 }
            drag = start
        }
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.75)) {
                drag = .zero
            }
        }
    }

    private func deal() {
        guard !dealt, !dealHeld else { return }
        if reduceMotion {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { dealt = true }
        } else {
            dealt = true
        }
    }

    // MARK: Trash hint

    /// After the very first swipe to delete (per deck kind), says it isn't gone yet.
    private func offerTrashHint() {
        guard let hint = style.trashHint, !hint.isSeen else { return }
        hint.markSeen()
        Task {
            // Let the thrown card clear the screen first.
            try? await Task.sleep(for: .seconds(0.45))
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { trashHint = hint }
        }
    }

    private func hideTrashHint() {
        guard trashHint != nil else { return }
        withAnimation(.smooth(duration: 0.3)) { trashHint = nil }
    }

    @ViewBuilder
    private var trashHintLayer: some View {
        if let hint = trashHint {
            SwipeTrashHintView(hint: hint) {
                haptics.play(.tap)
                hideTrashHint()
            }
            .padding(.bottom, actionBarHeight + DS.Spacing.s)
            .gesture(
                DragGesture(minimumDistance: 8).onEnded { value in
                    guard value.translation.height > 12 else { return }
                    hideTrashHint()
                }
            )
            .transition(
                .asymmetric(
                    insertion: .offset(y: 24).combined(with: .scale(scale: 0.94, anchor: .bottomLeading)).combined(with: .opacity),
                    removal: .offset(y: 16).combined(with: .opacity)
                )
            )
            .task {
                try? await Task.sleep(for: SwipeTrashHint.duration)
                guard !Task.isCancelled else { return }
                hideTrashHint()
            }
        }
    }

    // MARK: Loading

    private struct LoadKey: Hashable {
        let id: Item.ID
        let width: Int
        let height: Int

        init(id: Item.ID, size: CGSize) {
            self.id = id
            width = Int(size.width.rounded())
            height = Int(size.height.rounded())
        }
    }

    /// Loads the photo, then bakes the finished card off the main thread.
    private func loadContent(for item: Item) async {
        let size = cardSize
        guard size.width > 1, size.height > 1 else { return }
        if let existing = contents[item.id], existing.renderedSize == size { return }

        let isTop = visible.first?.id == item.id
        guard let raw = await load(item, size) else {
            if !Task.isCancelled {
                failed.insert(item.id)
                cardResolved(item)
            }
            return
        }
        guard !Task.isCancelled else { return }

        let photo = raw.image
        let scale = displayScale
        let output = await Task.detached(priority: isTop ? .userInitiated : .utility) {
            SwipeCardRenderer.render(photo: photo, size: size, scale: scale)
        }.value
        guard !Task.isCancelled else { return }

        var content = raw
        content.image = output.artwork
        content.palette = output.palette
        content.bleed = output.bleed
        content.renderedSize = size
        failed.remove(item.id)
        // Animated so the background glides to the first photo's colors.
        withAnimation(.easeInOut(duration: 0.9)) {
            contents[item.id] = content
        }
        cardResolved(item)
    }

    /// Deals once the whole pile is ready — or shortly after the top card is, so one slow
    /// (iCloud) photo behind doesn't hold up the table.
    private func cardResolved(_ item: Item) {
        guard !dealt else { return }
        if visible.allSatisfy({ contents[$0.id] != nil || failed.contains($0.id) }) {
            deal()
        } else if item.id == visible.first?.id {
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                deal()
            }
        }
    }

    /// Keeps only what's on screen plus the last thrown cards; everything else is freed.
    private func pruneContents(old: [Item.ID], new: [Item.ID]) {
        let left = old.filter { !new.contains($0) }
        recentlyLeft = Array((recentlyLeft.filter { !new.contains($0) } + left).suffix(undoCacheCount))
        let keep = Set(new).union(recentlyLeft)
        if contents.keys.contains(where: { !keep.contains($0) }) {
            contents = contents.filter { keep.contains($0.key) }
        }
        failed = failed.filter { keep.contains($0) }
    }

    // MARK: Action bar

    /// Delete and keep, mirrored around the center. Up / down stay swipe-only, unless the
    /// style asks for a smaller middle button (video compress). Buttons are actions, not
    /// directions: with a custom layout a tap throws the card where that swipe would.
    /// `decisionButton`, `captionText` and `labeled` take the screen's intent.
    /// Undo sits at the leading edge so it doesn't pull the group off center.
    /// With a middle button the trio is smaller, so it and undo fit a 375 pt screen.
    private var mainButtonSize: CGFloat {
        if isMinimal { return 64 }
        return style.middleButton == nil ? 72 : 60
    }
    private let middleButtonSize: CGFloat = 48
    /// Fixed, so a caption changing from video to video doesn't nudge the trio.
    private let middleSlotWidth: CGFloat = 68
    private var undoSize: CGFloat { isMinimal ? 44 : 40 }

    @ViewBuilder
    private var actionBar: some View {
        if let trashButton {
            HStack(alignment: .top, spacing: 0) {
                undoButton
                Spacer(minLength: 4)
                decisionButton(.left, size: mainButtonSize)
                Spacer(minLength: 4)
                decisionButton(.right, size: mainButtonSize)
                Spacer(minLength: 4)
                trashButton.frame(height: mainButtonSize)
            }
            .disabled(hidingID != nil || askingID != nil)
            .animation(DS.Motion.standard, value: canUndo)
        } else if let middle = style.middleButton {
            // Three buttons leave little room: undo takes its own slot in the row, mirrored
            // by an empty one, so the trio stays centered and never runs into it.
            HStack(alignment: .top, spacing: 0) {
                undoButton
                Spacer(minLength: DS.Spacing.xs)
                HStack(alignment: .top, spacing: DS.Spacing.s) {
                    decisionButton(.left, size: mainButtonSize)
                    decisionButton(middle, size: middleButtonSize)
                        .frame(width: middleSlotWidth)
                    decisionButton(.right, size: mainButtonSize)
                }
                Spacer(minLength: DS.Spacing.xs)
                undoButton.hidden().accessibilityHidden(true)
            }
            .animation(DS.Motion.standard, value: canUndo)
        } else {
            HStack(alignment: .top, spacing: DS.Spacing.xxxl) {
                decisionButton(.left, size: mainButtonSize)
                decisionButton(.right, size: mainButtonSize)
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topLeading) { undoButton }
            .animation(DS.Motion.standard, value: canUndo)
        }
    }

    private var undoButton: some View {
        Button(action: undo) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: undoSize, height: undoSize)
                .background(Circle().fill(DS.Palette.surface))
                .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .disabled(!canUndo)
        .opacity(canUndo ? 1 : DS.Opacity.disabled)
        // The hint above talks about this button: it ripples while the hint is up.
        .background {
            if let hint = trashHint {
                SwipeUndoPulse(swatch: hint.swatch)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .accessibilityLabel("Undo")
        // Level with the centers of the big buttons.
        .padding(.top, (mainButtonSize - undoSize) / 2)
    }

    private func decisionButton(_ intent: SwipeDirection, size: CGFloat) -> some View {
        let direction = style.direction(for: intent)
        let boost = direction != nil && dragDirection == direction ? progress : 0
        let action = look(for: intent)
        return labeled(intent) {
            Button {
                if let direction {
                    throwTop(direction)
                } else {
                    throwOffBoard(intent)
                }
            } label: {
                SwipeActionBadge(icon: action.icon, swatch: action.swatch, size: size, fill: boost)
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.86))
            .scaleEffect(1 + 0.12 * boost)
            .disabled(visible.isEmpty)
            .accessibilityLabel(action.accessibilityLabel)
            .accessibilityValue(captionText(for: intent) ?? "")
            // A smaller button sits centered in a full-height slot, so captions stay level.
            .frame(height: mainButtonSize)
        }
    }

    /// The button's look: its action wherever it sits, even off the board.
    private func look(for intent: SwipeDirection) -> SwipeActionStyle {
        style.direction(for: intent).map { style[$0] } ?? SwipeAction(intent: intent).style
    }

    private func captionText(for intent: SwipeDirection) -> String? {
        guard let caption, let top = visible.first else { return nil }
        return caption(top, intent)
    }

    /// Button with its caption underneath (only when the deck has captions).
    @ViewBuilder
    private func labeled(_ intent: SwipeDirection?, @ViewBuilder button: () -> some View) -> some View {
        if caption == nil {
            button()
        } else {
            VStack(spacing: 6) {
                button()
                Text(intent.flatMap(captionText) ?? " ")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(intent.map { look(for: $0).swatch.ink } ?? .clear)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: intent.flatMap(captionText))
                    .accessibilityHidden(true)
            }
        }
    }
}

extension SwipeDeck where Media == EmptyView {
    init(
        items: [Item],
        style: SwipeDeckStyle = .photos,
        load: @escaping (Item, CGSize) async -> SwipeCardContent?,
        onSwipe: @escaping (Item, SwipeDirection) -> Void,
        canUndo: Bool = false,
        onUndo: @escaping () -> SwipeDirection? = { nil },
        caption: ((Item, SwipeDirection) -> String?)? = nil,
        vault: SwipeVaultAction<Item>? = nil,
        confirms: [SwipeConfirmAction<Item>] = [],
        trashButton: SwipeTrashButton? = nil,
        header: AnyView? = nil,
        @ViewBuilder accessory: @escaping (Item, SwipeCardContent?) -> Accessory
    ) {
        self.init(
            items: items, style: style, load: load, onSwipe: onSwipe,
            canUndo: canUndo, onUndo: onUndo, caption: caption, vault: vault, confirms: confirms,
            trashButton: trashButton, header: header, accessory: accessory
        ) { _, _, _ in EmptyView() }
    }
}

extension SwipeDeck where Accessory == EmptyView, Media == EmptyView {
    init(
        items: [Item],
        style: SwipeDeckStyle = .photos,
        load: @escaping (Item, CGSize) async -> SwipeCardContent?,
        onSwipe: @escaping (Item, SwipeDirection) -> Void,
        canUndo: Bool = false,
        onUndo: @escaping () -> SwipeDirection? = { nil }
    ) {
        self.init(items: items, style: style, load: load, onSwipe: onSwipe, canUndo: canUndo, onUndo: onUndo) { _, _ in
            EmptyView()
        }
    }
}

// MARK: - Confirm

/// A swipe that asks before it counts — «В альбом» opens the album sheet, «Поделиться» the
/// share sheet. The card waits in the middle of the pile meanwhile; `ask` returns true to
/// throw it, false to leave it on top.
struct SwipeConfirmAction<Item> {
    /// The action that asks, wherever the user put it.
    let action: SwipeAction
    let ask: (Item) async -> Bool
}

// MARK: - Vault

/// What «Спрятать» on a card does for a given screen.
struct SwipeVaultAction<Item> {
    /// Moves the item into the vault (asks, copies, removes the original). True once it's done.
    let hide: (Item) async -> Bool
    /// The item is gone from the library: drop it from the screen's list.
    /// Runs inside the deck's animation, after the card has started sinking.
    let commit: (Item) -> Void
}

extension SwipeVaultAction where Item: SwipeVaultHideable {
    /// The usual pairing: hide the item's library asset, then let the screen forget it.
    static func asset(context: String? = nil, commit: @escaping (Item) -> Void) -> SwipeVaultAction {
        SwipeVaultAction(
            hide: { await VaultLibrary.shared.hide([$0.vaultAsset], context: context) == .hidden },
            commit: commit
        )
    }
}

/// Anything on a card that stands for one library asset.
protocol SwipeVaultHideable {
    var vaultAsset: PHAsset { get }
}

/// The scrim capsule in the card's top-leading corner: padlock + «Спрятать». Says exactly what it does.
struct SwipeHideButton: View {
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SwipeHideLabel(isBusy: isBusy)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.92))
        .disabled(isBusy)
        .accessibilityLabel("Hide in Vault")
        .accessibilityHint("The photo is encrypted in your vault and removed from your library")
    }
}

struct SwipeHideLabel: View {
    let isBusy: Bool
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 4 : 6) {
            ZStack {
                if isBusy {
                    ProgressView().controlSize(.mini).tint(DS.Palette.textOnColor)
                } else {
                    DSGlyphView(glyph: .lock, size: compact ? 12 : 16, weight: 0.13, color: DS.Palette.textOnColor)
                }
            }
            .frame(width: compact ? 12 : 16, height: compact ? 12 : 16)
            Text(isBusy ? "Hiding…" : "Hide")
                .font(.system(size: compact ? 10 : 15, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Palette.textOnColor)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, compact ? 8 : 12)
        .frame(height: compact ? 22 : 40)
        // A solid scrim keeps the white label readable over bright photos and light backdrops.
        .background(Capsule().fill(DS.Palette.scrim))
        .contentShape(.capsule)
        .animation(.smooth(duration: 0.2), value: isBusy)
    }
}
