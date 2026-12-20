import SwiftUI

/// The «С чего начать» suggestions as a small deck of cards.
///
/// - The best one is on top; the next ones peek out underneath, and dots say how many there are.
/// - Swipe the top card away (either side) — the next rises in its place; the thrown one goes to the back.
/// - «Не сейчас» turns the card into «Скрыли до завтра · Вернуть» for a few seconds,
///   then the next suggestion takes over — or the deck folds away if nothing is left.
///
///  ┌──────────────────────────────────────┐
///  │ ▣  С ЧЕГО НАЧАТЬ ━ • •   [Не сейчас] │
///  │ ▣  Тяжёлые видео                (→)  │
///  │    4,2 ГБ · 12 роликов               │
///  └┬────────────────────────────────────┬┘
///   └┬──────────────────────────────────┬┘   ← the next ones, waiting
///    └──────────────────────────────────┘
struct RecommendationDeck: View {
    let advisor: HomeAdvisor
    var isFeatured = true
    let onOpen: (AppMode) -> Void

    /// How long «Вернуть» stays after «Не сейчас».
    static let undoWindow: Duration = .seconds(4.5)

    @State private var dragX: CGFloat = 0
    @State private var dragAxis: Axis?
    @State private var dragEndedAt = Date.distantPast
    @State private var isThrowing = false
    /// The card just thrown to the back: it fades in there instead of popping.
    @State private var arriving: HomeRecommendation.Kind?
    @State private var width: CGFloat = 360
    /// Shown once: the top card nudges aside to show there's more underneath.
    @AppStorage("home.recommendationDeck.hintShown") private var hintShown = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let visibleLayers = 3
    /// Each card behind sits this much lower and smaller, so its edge peeks out.
    private static let depthOffset: CGFloat = 7
    private static let depthScale: CGFloat = 0.045
    private static let throwDistance: CGFloat = 90

    private var layerOffset: CGFloat { colorScheme == .light ? 0 : Self.depthOffset }

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(layers) { layer in
                layerView(layer)
            }
        }
        .padding(.bottom, CGFloat(max(0, layers.count - 1)) * layerOffset)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .simultaneousGesture(swipe)
        .animation(DS.Motion.standard, value: advisor.deck)
        .task(id: advisor.skipped?.id) { await settleAfterUndoWindow() }
        .task(id: advisor.deck.count > 1 && advisor.skipped == nil) { await showHintIfNeeded() }
    }

    // MARK: Layers

    private enum Content {
        case card(HomeRecommendation)
        case skipped(SkippedRecommendation)
    }

    private struct Layer: Identifiable {
        let id: String
        let content: Content
        /// 0 on top.
        let depth: Int
    }

    /// The «Скрыли» card (if any) on top, then the deck from the focused card on, wrapping around.
    private var layers: [Layer] {
        var items: [(id: String, content: Content)] = []
        if let skipped = advisor.skipped {
            items.append(("skipped-\(skipped.id)", .skipped(skipped)))
        }
        let deck = advisor.deck
        for step in deck.indices {
            let card = deck[(advisor.focusIndex + step) % deck.count]
            items.append((card.kind.rawValue, .card(card)))
        }
        return items.prefix(Self.visibleLayers).enumerated().map { depth, item in
            Layer(id: item.id, content: item.content, depth: depth)
        }
    }

    /// How far the next card has risen while the top one is dragged away: 0…1.
    private var progress: CGFloat {
        min(1, abs(dragX) / max(1, width * 0.55))
    }

    private func layerView(_ layer: Layer) -> some View {
        let isTop = layer.depth == 0
        // Cards behind move up one place as the top card leaves.
        let depth: CGFloat = isTop ? 0 : max(0, CGFloat(layer.depth) - progress)
        let tilt: Double = isTop ? Double(dragX / max(1, width)) * 7 : 0
        let isArriving = layer.id == arriving?.rawValue
        let visibility = colorScheme == .light ? Double(max(0, 1 - depth)) : 1

        return layerContent(layer, depth: depth)
            .allowsHitTesting(isTop && !isThrowing)
            .accessibilityHidden(!isTop)
            .scaleEffect(1 - depth * Self.depthScale, anchor: .bottom)
            .offset(y: depth * layerOffset)
            .rotationEffect(.degrees(tilt), anchor: .bottom)
            .offset(x: isTop ? dragX : 0)
            .opacity(isArriving ? 0 : visibility)
            .zIndex(-Double(layer.depth))
            .transition(.blurReplace)
    }

    @ViewBuilder
    private func layerContent(_ layer: Layer, depth: CGFloat) -> some View {
        switch layer.content {
        case .card(let card):
            let skipAction: (() -> Void)? = layer.depth == 0 ? { skip() } : nil
            let pageIndex: Int = advisor.deck.firstIndex(of: card) ?? 0
            let faded = colorScheme == .light ? 1 : Double(max(0, 1 - depth))
            RecommendationCard(
                recommendation: card,
                lowStorage: advisor.lowStorage,
                page: pageIndex,
                pageCount: advisor.deck.count,
                contentOpacity: faded,
                isFeatured: isFeatured,
                onOpen: { open(card) },
                onSkip: skipAction,
                onStep: { step($0) }
            )
        case .skipped(let skipped):
            RecommendationSkippedCard(skipped: skipped, window: Self.undoWindow, onUndo: undo)
        }
    }

    // MARK: Actions

    private func open(_ card: HomeRecommendation) {
        // A swipe that ends over the card isn't a tap.
        guard dragAxis != .horizontal, Date.now.timeIntervalSince(dragEndedAt) > 0.3, !isThrowing else { return }
        onOpen(card.mode)
    }

    private func skip() {
        guard !isThrowing else { return }
        DSHaptics.shared.play(.tap)
        withAnimation(.smooth(duration: 0.4)) { advisor.skipCurrent() }
        if let skipped = advisor.skipped {
            AccessibilityNotification.Announcement(
                "\(skipped.snooze.headline): \(skipped.recommendation.title). Можно вернуть."
            ).post()
        }
    }

    private func undo() {
        DSHaptics.shared.play(.undo)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { advisor.undoSkip() }
    }

    /// VoiceOver flipping through the deck.
    private func step(_ delta: Int) {
        withAnimation(DS.Motion.standard) { advisor.step(by: delta) }
    }

    private func settleAfterUndoWindow() async {
        guard let id = advisor.skipped?.id else { return }
        try? await Task.sleep(for: Self.undoWindow)
        guard !Task.isCancelled, advisor.skipped?.id == id else { return }
        withAnimation(.smooth(duration: 0.45)) { advisor.settleSkip() }
    }

    // MARK: Swipe

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard advisor.skipped == nil, !isThrowing else { return }
                if dragAxis == nil {
                    let horizontal = abs(value.translation.width) > abs(value.translation.height)
                    dragAxis = horizontal ? .horizontal : .vertical
                }
                guard dragAxis == .horizontal else { return }
                let dx = value.translation.width
                // A lone card only gives a little: there's nothing underneath.
                dragX = advisor.deck.count > 1 ? dx : dx / (1 + abs(dx) / 60)
            }
            .onEnded { value in
                let wasHorizontal = dragAxis == .horizontal
                dragAxis = nil
                guard wasHorizontal, !isThrowing else { return }
                dragEndedAt = .now

                let predicted = value.predictedEndTranslation.width
                let committed = abs(dragX) > Self.throwDistance || abs(predicted) > Self.throwDistance * 2.5
                if committed, advisor.deck.count > 1, advisor.skipped == nil {
                    let direction: CGFloat = (abs(dragX) > 4 ? dragX : predicted) < 0 ? -1 : 1
                    throwTopCard(toward: direction)
                } else {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) { dragX = 0 }
                }
            }
    }

    /// The top card flies off; the next one has already risen in its place.
    private func throwTopCard(toward direction: CGFloat) {
        isThrowing = true
        DSHaptics.shared.play(.swipeKeep)
        let thrown = advisor.recommendation?.kind

        withAnimation(.smooth(duration: 0.3)) {
            dragX = direction * (width + 80)
        } completion: {
            // Positions after the swap match the ones the animation ended on — no jump.
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                advisor.step(by: 1)
                dragX = 0
                arriving = thrown
            }
            isThrowing = false
            DispatchQueue.main.async {
                withAnimation(.smooth(duration: 0.35)) { arriving = nil }
            }
        }
    }

    /// The first time there's more than one suggestion, the top card shifts aside
    /// and settles back — showing the next one underneath.
    private func showHintIfNeeded() async {
        guard advisor.deck.count > 1, advisor.skipped == nil, !hintShown, !reduceMotion else { return }
        try? await Task.sleep(for: .seconds(1.4))
        guard !Task.isCancelled, dragX == 0, dragAxis == nil, !isThrowing else { return }
        hintShown = true
        withAnimation(.smooth(duration: 0.5)) { dragX = -width * 0.24 }
        try? await Task.sleep(for: .seconds(0.65))
        guard dragAxis == nil, !isThrowing else { return }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.62)) { dragX = 0 }
    }
}

#Preview("Deck") {
    let advisor = HomeAdvisor(preview: [
        HomeRecommendation(kind: .similar, title: "Похожие и дубли", value: "1,1 ГБ", detail: "38 групп"),
        HomeRecommendation(kind: .heavyVideos, title: "Тяжёлые видео", value: "4,2 ГБ", detail: "12 роликов"),
        HomeRecommendation(kind: .dailyPortion, title: "Порция на сегодня", value: "50 фото", detail: "≈ 3 мин"),
    ])
    return RecommendationDeck(advisor: advisor) { _ in }
        .padding(DS.Spacing.screen)
        .frame(maxHeight: .infinity, alignment: .top)
        .dsScreenBackground()
}
