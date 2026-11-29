import SwiftUI
import UIKit

/// Interactive card stack + action bar.
///
/// - Drag: 3D tilt, glare, stamp; cards behind rise as you pull.
/// - Release past the threshold (or flick fast) to throw the card.
/// - Buttons throw programmatically; undo brings the last card back from its side.
struct SwipeDeck<Item: Identifiable>: View {
    /// Remaining items, top card first. Only the first few are rendered.
    let items: [Item]
    let load: (Item, CGSize) async -> SwipeCardContent?
    let onSwipe: (Item, SwipeDirection) -> Void
    var canUndo: Bool = false
    var onUndo: () -> SwipeDirection? = { nil }
    /// Tiny image of the top card for the ambient background.
    @Binding var ambient: UIImage?

    @State private var contents: [Item.ID: SwipeCardContent] = [:]
    @State private var drag: CGSize = .zero
    @State private var deckSize: CGSize = .zero
    @State private var isThrowing = false
    @State private var pendingReturn: SwipeDirection?
    @State private var armed: SwipeDirection?
    @State private var commits = 0
    @State private var undos = 0
    @State private var bursts: [SwipeBurst] = []

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let depthCount = 4
    /// How far each card behind peeks out above the one in front.
    private let peek: CGFloat = 12

    private var visible: [Item] { Array(items.prefix(depthCount)) }
    private var threshold: CGFloat { max(90, deckSize.width * 0.3) }
    private var progress: CGFloat { min(1, abs(drag.width) / threshold) }
    private var tilt: CGFloat { max(-1, min(1, drag.width / threshold)) }
    private var dragDirection: SwipeDirection? {
        if drag.width < -2 { return .left }
        if drag.width > 2 { return .right }
        return nil
    }

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    ForEach(Array(visible.enumerated()).reversed(), id: \.element.id) { depth, item in
                        card(item, depth: depth)
                            // Leave room above for the cards peeking out behind.
                            .frame(height: max(0, geo.size.height - peek * 2))
                    }

                    ForEach(bursts) { burst in
                        SwipeBurstView(burst: burst)
                            .offset(x: burst.direction.sign * geo.size.width * 0.34)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .onAppear { deckSize = geo.size }
                .onChange(of: geo.size) { _, size in deckSize = size }
            }
            .task(id: visible.map(\.id)) { await loadVisible() }

            actionBar
        }
        .onChange(of: visible.first?.id) { _, _ in
            syncAmbient()
            flyBackIfNeeded()
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: armed) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: commits)
        .sensoryFeedback(.impact(weight: .light), trigger: undos)
    }

    // MARK: Card

    @ViewBuilder
    private func card(_ item: Item, depth: Int) -> some View {
        let isTop = depth == 0
        // Cards behind move one step forward as the top card is dragged away.
        let level = isTop ? 0 : max(0, CGFloat(depth) - progress)
        let opacity = min(1, max(0, CGFloat(depthCount - 1) - level))

        SwipeCardView(
            content: contents[item.id],
            decision: isTop ? dragDirection : nil,
            progress: isTop ? progress : 0,
            tilt: isTop && !reduceMotion ? tilt : 0
        )
        .scaleEffect(1 - 0.06 * level, anchor: .top)
        .offset(y: -peek * level)
        .brightness(-0.04 * Double(level))
        .opacity(Double(opacity))
        .offset(isTop ? drag : .zero)
        .rotationEffect(.degrees(isTop ? Double(drag.width / 16) : 0), anchor: .bottom)
        .rotation3DEffect(
            .degrees(isTop && !reduceMotion ? Double(drag.width / 28) : 0),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.45
        )
        .zIndex(Double(depthCount - depth))
        .allowsHitTesting(isTop)
        .gesture(dragGesture(for: item))
        .accessibilityElement(children: .combine)
        .accessibilityHint(isTop ? "Свайп влево — удалить, вправо — оставить" : "")
        .accessibilityAction(named: "Удалить") { throwTop(.left) }
        .accessibilityAction(named: "Оставить") { throwTop(.right) }
        .accessibilityHidden(!isTop)
    }

    // MARK: Gesture

    private func dragGesture(for item: Item) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard !isThrowing else { return }
                drag = value.translation
                let width = value.translation.width
                let newArmed: SwipeDirection? = abs(width) >= threshold ? (width < 0 ? .left : .right) : nil
                if newArmed != armed { armed = newArmed }
            }
            .onEnded { value in
                guard !isThrowing else { return }
                let width = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let flicked = abs(predicted) > deckSize.width * 0.9 && (predicted < 0) == (width < 0)

                if abs(width) >= threshold || flicked {
                    throwTop(width < 0 ? .left : .right, vertical: value.predictedEndTranslation.height)
                } else {
                    armed = nil
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) {
                        drag = .zero
                    }
                }
            }
    }

    // MARK: Actions

    private func throwTop(_ direction: SwipeDirection, vertical: CGFloat = 0) {
        guard !isThrowing, let item = visible.first else { return }
        isThrowing = true
        armed = nil
        commits += 1
        if !reduceMotion {
            spawnBurst(direction)
        }

        let target = CGSize(
            width: direction.sign * max(deckSize.width, 300) * 1.5,
            height: drag.height + vertical * 0.3
        )
        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
            drag = target
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onSwipe(item, direction)
                drag = .zero
            }
            isThrowing = false
        }
    }

    private func undo() {
        guard !isThrowing, let direction = onUndo() else { return }
        undos += 1
        pendingReturn = direction
    }

    /// After undo the restored card appears off-screen on the side it left from and springs back.
    private func flyBackIfNeeded() {
        guard let direction = pendingReturn else { return }
        pendingReturn = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            drag = CGSize(width: direction.sign * max(deckSize.width, 300) * 1.3, height: -40)
        }
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.75)) {
                drag = .zero
            }
        }
    }

    private func spawnBurst(_ direction: SwipeDirection) {
        let burst = SwipeBurst(direction: direction)
        bursts.append(burst)
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            bursts.removeAll { $0.id == burst.id }
        }
    }

    // MARK: Loading

    private func loadVisible() async {
        let size = deckSize == .zero ? CGSize(width: 360, height: 540) : deckSize
        for item in visible where contents[item.id] == nil {
            if let content = await load(item, size) {
                contents[item.id] = content
                if item.id == visible.first?.id { syncAmbient() }
            }
            if Task.isCancelled { return }
        }
        if contents.count > 12 {
            let keep = Set(visible.map(\.id))
            contents = contents.filter { keep.contains($0.key) }
        }
    }

    private func syncAmbient() {
        ambient = visible.first.flatMap { contents[$0.id]?.backdrop }
    }

    // MARK: Action bar

    private var actionBar: some View {
        HStack(spacing: DS.Spacing.xl) {
            decisionButton(.left)

            Button(action: undo) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .disabled(!canUndo || isThrowing)
            .opacity(canUndo ? 1 : 0.4)
            .accessibilityLabel("Отменить")

            decisionButton(.right)
        }
        .animation(DS.Motion.standard, value: canUndo)
    }

    private func decisionButton(_ direction: SwipeDirection) -> some View {
        let boost = dragDirection == direction ? progress : 0
        return Button {
            throwTop(direction)
        } label: {
            DSGlossyBadge(systemName: direction.symbol, swatch: direction.swatch, size: 72)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.86))
        .scaleEffect(1 + 0.2 * boost)
        .disabled(visible.isEmpty)
        .accessibilityLabel(direction.label)
    }
}
