import Photos
import SwiftUI

/// One pass with swipes over a grid's items («Мусорные», «Похожие», «Сжать фото / видео»).
///
/// Swipes only tick and untick — the very same selection the grid shows — so the two views
/// can be switched at any moment and always agree. The pass remembers where it stopped,
/// so going back to the grid and returning picks up at the same card.
struct SwipeReviewSession {
    struct Step {
        let id: String
        let direction: SwipeDirection
        /// Selection before the swipe — what undo puts back.
        let wasSelected: Bool
        /// `position` before the swipe.
        let position: Int
    }

    /// What the pass covers, e.g. the tab or filter it was dealt for.
    private(set) var key: String?
    /// Items as they were dealt.
    private(set) var order: [String] = []
    /// Index in `order` of the next card.
    private(set) var position = 0
    private(set) var history: [Step] = []

    init() {}

    private init(key: String, ids: [String]) {
        self.key = key
        var seen = Set<String>()
        order = ids.filter { seen.insert($0).inserted }
    }

    func isDealt(for key: String) -> Bool { self.key == key }

    /// Deals a new pile when the key changed; the same key keeps its place.
    mutating func prepare(key: String, ids: [String]) {
        guard self.key != key else { return }
        self = SwipeReviewSession(key: key, ids: ids)
    }

    /// Back to the first card, with the same items.
    mutating func restart(ids: [String]) {
        guard let key else { return }
        self = SwipeReviewSession(key: key, ids: ids)
    }

    /// Ids still to swipe that are still around.
    func remaining(in live: Set<String>) -> [String] {
        order[min(position, order.count)...].filter(live.contains)
    }

    mutating func record(_ id: String, _ direction: SwipeDirection, wasSelected: Bool) {
        history.append(Step(id: id, direction: direction, wasSelected: wasSelected, position: position))
        if let index = order[min(position, order.count)...].firstIndex(of: id) {
            position = index + 1
        }
    }

    mutating func popLast() -> Step? {
        guard let step = history.popLast() else { return nil }
        position = step.position
        return step
    }
}

// MARK: - Deck

/// Swipe deck over a grid's selection. `picks` is the direction that ticks an item —
/// left where the grid picks what to delete, right where it picks what to compress;
/// the other direction unticks it. Once every card is swiped, `finish` takes over.
struct SelectionSwipeView<Item: Identifiable, Accessory: View, Media: View, Finish: View>: View where Item.ID == String {
    @Binding var session: SwipeReviewSession
    /// A new key deals a new pile (another tab, another filter).
    let key: String
    /// Live items in deal order; ones that disappear are skipped.
    let items: [Item]
    let style: SwipeDeckStyle
    let picks: SwipeDirection
    let isSelected: (Item) -> Bool
    let setSelected: (Item, Bool) -> Void
    /// Item and the card's size in pixels.
    let load: (Item, CGSize) async -> SwipeCardContent?
    var caption: ((Item, SwipeDirection) -> String?)? = nil
    @ViewBuilder let accessory: (Item, SwipeCardContent?) -> Accessory
    @ViewBuilder let media: (Item, SwipeCardContent?, Bool) -> Media
    @ViewBuilder let finish: () -> Finish

    @Environment(\.displayScale) private var displayScale

    private var lookup: [String: Item] {
        Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Before the session catches up with a new key, the whole pile is still ahead.
    private var remaining: [Item] {
        let lookup = lookup
        let ids = session.isDealt(for: key)
            ? session.remaining(in: Set(lookup.keys))
            : items.map(\.id)
        var seen = Set<String>()
        return ids.compactMap { seen.insert($0).inserted ? lookup[$0] : nil }
    }

    var body: some View {
        let remaining = remaining
        ZStack {
            if remaining.isEmpty, session.isDealt(for: key) {
                finish()
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else {
                SwipeDeck(
                    items: remaining,
                    style: style,
                    load: { [displayScale] item, size in
                        await load(item, CGSize(width: size.width * displayScale, height: size.height * displayScale))
                    },
                    onSwipe: swipe,
                    canUndo: session.isDealt(for: key) && !session.history.isEmpty,
                    onUndo: undo,
                    caption: caption,
                    accessory: accessory,
                    media: media
                )
                .id(key)
                .transition(.opacity)
            }
        }
        .animation(DS.Motion.standard, value: remaining.isEmpty)
        .onAppear(perform: prepare)
        .onChange(of: key) { _, _ in prepare() }
    }

    private func prepare() {
        session.prepare(key: key, ids: items.map(\.id))
    }

    private func swipe(_ item: Item, _ direction: SwipeDirection) {
        prepare()
        session.record(item.id, direction, wasSelected: isSelected(item))
        setSelected(item, direction == picks)
    }

    private func undo() -> SwipeDirection? {
        guard let step = session.popLast() else { return nil }
        if let item = lookup[step.id] {
            setSelected(item, step.wasSelected)
        }
        return step.direction
    }
}

extension SelectionSwipeView where Media == EmptyView {
    init(
        session: Binding<SwipeReviewSession>,
        key: String,
        items: [Item],
        style: SwipeDeckStyle,
        picks: SwipeDirection,
        isSelected: @escaping (Item) -> Bool,
        setSelected: @escaping (Item, Bool) -> Void,
        load: @escaping (Item, CGSize) async -> SwipeCardContent?,
        caption: ((Item, SwipeDirection) -> String?)? = nil,
        @ViewBuilder accessory: @escaping (Item, SwipeCardContent?) -> Accessory,
        @ViewBuilder finish: @escaping () -> Finish
    ) {
        self.init(
            session: session, key: key, items: items, style: style, picks: picks,
            isSelected: isSelected, setSelected: setSelected, load: load, caption: caption,
            accessory: accessory, media: { _, _, _ in EmptyView() }, finish: finish
        )
    }
}

extension SelectionSwipeView where Accessory == EmptyView, Media == EmptyView {
    init(
        session: Binding<SwipeReviewSession>,
        key: String,
        items: [Item],
        style: SwipeDeckStyle,
        picks: SwipeDirection,
        isSelected: @escaping (Item) -> Bool,
        setSelected: @escaping (Item, Bool) -> Void,
        load: @escaping (Item, CGSize) async -> SwipeCardContent?,
        caption: ((Item, SwipeDirection) -> String?)? = nil,
        @ViewBuilder finish: @escaping () -> Finish
    ) {
        self.init(
            session: session, key: key, items: items, style: style, picks: picks,
            isSelected: isSelected, setSelected: setSelected, load: load, caption: caption,
            accessory: { _, _ in EmptyView() }, media: { _, _, _ in EmptyView() }, finish: finish
        )
    }
}

extension SwipeCardContent {
    /// A library photo (or a video's poster) as a card: date on top, `subtitle` under it.
    static func asset(_ asset: PHAsset, pixels: CGSize, subtitle: String?) async -> SwipeCardContent? {
        guard let image = await PhotoManager.shared.requestThumbnail(for: asset, targetSize: pixels) else { return nil }
        return SwipeCardContent(
            image: image,
            title: asset.creationDate.map(DS.Format.date),
            subtitle: subtitle,
            isFavorite: asset.isFavorite
        )
    }
}

// MARK: - Finish

/// End of a swipe pass: what it came to, the mode's main action, and the way back to the grid.
struct SwipeReviewFinish<Actions: View>: View {
    let mode: AppMode
    let title: String
    let message: String
    var onUndo: (() -> Void)?
    let onRestart: () -> Void
    let onGrid: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            ModeIllustration(mode: mode, size: 132, showsSparkles: true)
                .padding(DS.Spacing.xl)
                .dsGlossy(mode.swatch, radius: 42)

            VStack(spacing: DS.Spacing.xs) {
                Text(title)
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(message)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .contentTransition(.numericText())
            }

            Spacer()

            VStack(spacing: DS.Spacing.s) {
                actions()

                Button(action: onGrid) {
                    Label {
                        Text("Открыть сеткой")
                    } icon: {
                        DSGlyphView(glyph: .grid, size: 18, weight: 0.1, color: DS.Palette.textPrimary)
                    }
                }
                .buttonStyle(.dsSecondary)

                HStack(spacing: DS.Spacing.l) {
                    if let onUndo {
                        quiet("Вернуть последнее", systemImage: "arrow.uturn.backward") {
                            DSHaptics.shared.play(.undo)
                            onUndo()
                        }
                    }
                    quiet("Пройти заново", systemImage: "arrow.counterclockwise") {
                        DSHaptics.shared.play(.deal)
                        onRestart()
                    }
                }
                .padding(.top, DS.Spacing.xxs)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    private func quiet(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
    }
}

// MARK: - Toolbar

/// What the swipes picked for compression so far; opens the setup with it.
struct SwipeCompressCounter: View {
    let count: Int
    let noun: String
    let swatch: DS.Swatch
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                DSGlyphView(glyph: .squeeze, size: 17, weight: 0.11, style: AnyShapeStyle(swatch.gradient))
                Text("\(count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(tint)
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .padding(.horizontal, 4)
            .animation(.snappy, value: count)
        }
        .accessibilityLabel("К сжатию: \(count) \(noun). Сжать")
    }
}

// MARK: - Screen helpers

extension View {
    /// While cards are up, the deck's own full-screen mesh covers everything — skip the aurora
    /// behind it, whose blur the GPU would otherwise keep recompositing.
    func swipeReviewBackground(_ isSwiping: Bool) -> some View {
        background {
            if isSwiping {
                DS.Palette.background.ignoresSafeArea()
            } else {
                DSAuroraBackground()
            }
        }
    }
}
