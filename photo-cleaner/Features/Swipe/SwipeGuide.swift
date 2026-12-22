import SwiftUI

/// First-run coach mark for the swipe decks: a small card is dragged in each of the four
/// directions in turn, its stamp lands, and the matching label around it lights up.
/// The labels are buttons: a tap plays that direction right away, and the loop goes on from it.
/// Ends with «Я понял». Shown once per deck kind.
enum SwipeGuideKind: String {
    case photos, videos

    var storageKey: String { "swipeGuide.\(rawValue).seen" }

    fileprivate var style: SwipeDeckStyle {
        switch self {
        case .photos: .photos.customized()
        case .videos: .videos.customized()
        }
    }

    fileprivate var image: String {
        switch self {
        case .photos: "story-canoe"
        case .videos: "story-hiker"
        }
    }

    fileprivate var swatch: DS.Swatch {
        switch self {
        case .photos: .ocean
        case .videos: .sunset
        }
    }

    /// Debug: `-resetSwipeGuide` brings both guides back, and the trash hints after them.
    static func resetAll() {
        for kind in [SwipeGuideKind.photos, .videos] {
            UserDefaults.standard.removeObject(forKey: kind.storageKey)
        }
        SwipeTrashHint.resetAll()
    }
}

extension EnvironmentValues {
    /// While the first-run guide is pending or on screen, the deck holds its deal-in so the
    /// cards fly in only once the guide is gone.
    @Entry var swipeDealHeld = false
}

extension View {
    /// Shows the swipe guide once, as soon as the deck is on screen (`isEligible`).
    func swipeGuide(_ kind: SwipeGuideKind, isEligible: Bool) -> some View {
        modifier(SwipeGuideModifier(kind: kind, isEligible: isEligible))
    }
}

private struct SwipeGuideModifier: ViewModifier {
    let kind: SwipeGuideKind
    let isEligible: Bool

    @AppStorage private var seen: Bool
    @State private var isPresented = false
    /// The guide has started fading out: the cards can start flying in under it.
    @State private var isLeaving = false

    init(kind: SwipeGuideKind, isEligible: Bool) {
        self.kind = kind
        self.isEligible = isEligible
        _seen = AppStorage(wrappedValue: false, kind.storageKey)
    }

    func body(content: Content) -> some View {
        content
            // Above the navigation bar too, so nothing else is tappable until it's dismissed.
            .environment(\.swipeDealHeld, isEligible && !seen && !isLeaving)
            .fullScreenCover(isPresented: $isPresented) {
                SwipeGuideView(kind: kind, onLeave: { isLeaving = true }) {
                    seen = true
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { isPresented = false }
                }
                .presentationBackground(.clear)
            }
            .task(id: isEligible) {
                guard isEligible, !seen else { return }
                // Let the push transition settle; the deck holds its cards until we're done.
                try? await Task.sleep(for: .seconds(0.35))
                guard !Task.isCancelled else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isPresented = true }
            }
    }
}

// MARK: - Guide

private struct SwipeGuideView: View {
    let kind: SwipeGuideKind
    var onLeave: () -> Void = {}
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var start = Date.now
    /// The last label tapped, and where it caught the card.
    @State private var pick: Pick?

    private struct Pick {
        let direction: SwipeDirection
        let date: Date
        /// When the picked direction starts moving.
        let settled: Date
        /// The drag the tap interrupted: the card settles from it before the picked one starts.
        let interrupted: (direction: SwipeDirection, drag: CGFloat)
    }

    /// Order the card is dragged in.
    private let order: [SwipeDirection] = [.left, .right, .up, .down]
    private static let segment: Double = 1.55
    /// How long an interrupted card takes to settle back to the middle.
    private static let settle: Double = 0.18
    private let cardSize = CGSize(width: 140, height: 186)

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: DS.Spacing.l)

            VStack(spacing: DS.Spacing.xs) {
                Text("Drag in\u{00A0}any direction")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Each direction has its own action")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, DS.Spacing.xl)

            TimelineView(.animation(paused: reduceMotion)) { context in
                stage(at: context.date)
            }
            .frame(height: 470)

            Spacer(minLength: DS.Spacing.l)

            Button("Got It", action: dismiss)
                .buttonStyle(.dsPrimary)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DS.Palette.background.ignoresSafeArea() }
        .opacity(isVisible ? 1 : 0)
        .onAppear {
            start = .now
            withAnimation(.easeOut(duration: 0.3)) { isVisible = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, dismiss)
    }

    private func dismiss() {
        DSHaptics.shared.play(.tap)
        onLeave()
        withAnimation(.easeIn(duration: 0.22)) { isVisible = false }
        Task {
            try? await Task.sleep(for: .seconds(0.22))
            onDone()
        }
    }

    // MARK: Stage

    /// Where we are in the loop: the direction being shown and how far it's dragged (0…1).
    private func phase(at date: Date) -> (direction: SwipeDirection, drag: CGFloat, press: CGFloat) {
        // No loop: the card rests in the middle, then stays where the tapped label sends it.
        if reduceMotion { return (pick?.direction ?? order[0], pick == nil ? 0 : 1, 0) }
        if let pick, date < pick.settled {
            let left = 1 - Curve.easeInOut(Curve.p(date.timeIntervalSince(pick.date), 0, Self.settle))
            return (pick.interrupted.direction, pick.interrupted.drag * left, 0)
        }

        let t = max(0, date.timeIntervalSince(start))
        let loop = Self.segment * Double(order.count)
        let local = t.truncatingRemainder(dividingBy: loop)
        let index = min(order.count - 1, Int(local / Self.segment))
        let s = local - Double(index) * Self.segment

        let press = Curve.p(s, 0, 0.2) - Curve.p(s, 0.95, 1.1)
        let out = Curve.easeInOut(Curve.p(s, 0.2, 0.75))
        let back = Curve.backOut(Curve.p(s, 0.95, 1.35))
        return (order[index], out * (1 - back), press)
    }

    /// A tapped label: its direction plays now, whatever the loop was showing.
    private func play(_ direction: SwipeDirection) {
        guard let index = order.firstIndex(of: direction) else { return }
        DSHaptics.shared.play(.tap)
        let now = Date.now
        let current = phase(at: now)
        let settled = now.addingTimeInterval(abs(current.drag) > 0.01 ? Self.settle : 0)
        pick = Pick(direction: direction, date: now, settled: settled, interrupted: (current.direction, current.drag))
        // The loop's clock is set so that this direction's turn has just started
        // (a hair past its edge, so rounding never shows a frame of the previous one).
        start = settled.addingTimeInterval(-Double(index) * Self.segment - 0.001)
    }

    private func stage(at date: Date) -> some View {
        let (active, drag, press) = phase(at: date)
        let travel: CGFloat = 42
        let offset = CGSize(width: active.sign * travel * drag, height: active.verticalSign * travel * drag)

        return ZStack {
            ForEach(order.indices, id: \.self) { index in
                let direction = order[index]
                Button { play(direction) } label: {
                    label(direction, isActive: reduceMotion || direction == active, boost: direction == active ? drag : 0)
                        .padding(DS.Spacing.xs)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.86))
                .accessibilityLabel(kind.style[direction].accessibilityLabel)
                .offset(labelOffset(direction))
            }

            card(direction: active, drag: drag)
                .offset(offset)
                .rotationEffect(.degrees(Double(active.sign) * 9 * Double(drag)), anchor: .bottom)
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind.style.cardHint)

            if !reduceMotion {
                // The fingertip: a flat translucent dot with a crisp edge.
                Circle()
                    .fill(DS.Palette.stroke)
                    .overlay(Circle().strokeBorder(DS.Palette.textSecondary, lineWidth: DS.Line.emphasis))
                    .frame(width: 34, height: 34)
                    .scaleEffect(1.15 - 0.15 * press)
                    .opacity(Double(press))
                    .offset(x: offset.width, y: offset.height + cardSize.height * 0.36)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    private func labelOffset(_ direction: SwipeDirection) -> CGSize {
        switch direction {
        case .left: CGSize(width: -cardSize.width / 2 - 92, height: 0)
        case .right: CGSize(width: cardSize.width / 2 + 92, height: 0)
        case .up: CGSize(width: 0, height: -cardSize.height / 2 - 100)
        case .down: CGSize(width: 0, height: cardSize.height / 2 + 84)
        }
    }

    private func label(_ direction: SwipeDirection, isActive: Bool, boost: CGFloat) -> some View {
        let action = kind.style[direction]
        return VStack(spacing: 6) {
            SwipeActionBadge(icon: action.icon, swatch: action.swatch, size: 44, fill: isActive ? 1 : 0)
            Text(action.label)
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(isActive ? DS.Palette.textPrimary : DS.Palette.textTertiary)
                .fixedSize()
        }
        .scaleEffect(1 + 0.12 * boost)
        .animation(.easeOut(duration: 0.25), value: isActive)
    }

    private func card(direction: SwipeDirection, drag: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        let action = kind.style[direction]
        return DS.Palette.surfaceMuted
            .overlay {
                Image(kind.image)
                    .resizable()
                    .scaledToFill()
            }
            .overlay {
                if kind == .videos {
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(DS.Palette.scrim))
                        .opacity(Double(1 - drag))
                }
            }
            .overlay { action.swatch.fill.opacity(0.32 * Double(drag)) }
            // Badge only: the label around the card already names the action.
            .overlay {
                SwipeActionBadge(icon: action.icon, swatch: action.swatch, size: 52)
                    .scaleEffect(0.6 + 0.4 * drag)
                    .opacity(Double(drag))
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: 1) }
            .overlay {
                shape.strokeBorder(action.swatch.fill, lineWidth: 3).opacity(Double(drag))
            }
            .frame(width: cardSize.width, height: cardSize.height)
    }
}

private enum Curve {
    static func p(_ t: Double, _ start: Double, _ end: Double) -> CGFloat {
        CGFloat(min(1, max(0, (t - start) / (end - start))))
    }

    static func easeInOut(_ x: CGFloat) -> CGFloat { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }

    static func backOut(_ x: CGFloat) -> CGFloat {
        let c1: CGFloat = 1.4
        return 1 + (c1 + 1) * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }
}

#Preview {
    SwipeGuideView(kind: .photos) {}
}
