import SwiftUI

/// Under the toolbar: today's swipes as five segments, and at the end the gift they lead to.
///
///  ▬▬▬▬ ▬▬▬▬ ▬▬░░ ░░░░ ░░░░  🎁
///  22 of 150         128 more to the gift
///
/// Each segment that fills gives a light tap. With the gift earned the box turns gold and
/// wiggles now and then; once opened it shows a check.
struct SwipeDailyProgress: View {
    enum GiftMark: Equatable {
        /// Not there yet.
        case locked
        /// Earned, waiting to be opened after the cleanup.
        case ready
        /// Opened today.
        case opened
    }

    let fraction: Double
    /// «22 из 150» on the left.
    var count: String? = nil
    /// «ещё 128 до подарка» on the right.
    var note: String? = nil
    /// `nil` — no gift at the end (Premium, videos).
    var gift: GiftMark? = nil

    static let segments = 5

    private var filledSegments: Int { Int((min(1, max(0, fraction)) * Double(Self.segments)).rounded(.down)) }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: DS.Spacing.xs) {
                bar
                if let gift {
                    GiftMarkView(mark: gift)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            if count != nil || note != nil {
                HStack {
                    if let count { Text(count) }
                    Spacer(minLength: DS.Spacing.xs)
                    if let note {
                        Text(note)
                            .foregroundStyle(gift == .ready ? DS.Swatch.gold.ink : DS.Palette.textSecondary)
                    }
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
                .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, DS.Spacing.l)
        .padding(.top, DS.Spacing.xs)
        .padding(.bottom, DS.Spacing.xxs)
        .animation(.snappy, value: fraction)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: gift)
        .sensoryFeedback(trigger: filledSegments) { old, new in
            new > old ? .impact(weight: .light) : nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var bar: some View {
        HStack(spacing: 4) {
            ForEach(0..<Self.segments, id: \.self) { index in
                let fill = min(1, max(0, fraction * Double(Self.segments) - Double(index)))
                Capsule()
                    .fill(DS.Palette.stroke)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule()
                                .fill(segmentColor)
                                .frame(width: geo.size.width * fill)
                        }
                    }
                    .clipShape(Capsule())
            }
        }
        .frame(height: 6)
    }

    /// Gold once the gift is earned: the bar and the box speak the same color.
    private var segmentColor: Color {
        gift == .ready ? DS.Swatch.gold.fill : DS.Palette.accent
    }

    private var accessibilityText: String {
        [count, note].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The small box at the end of the bar.
private struct GiftMarkView: View {
    let mark: SwipeDailyProgress.GiftMark

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch mark {
        case .locked:
            GiftBox(size: 24)
                .grayscale(1)
                .opacity(0.45)
        case .ready:
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let cycle = t.truncatingRemainder(dividingBy: 2.6)
                let wiggle = cycle < 0.5 ? sin(cycle * 34) * 12 * (1 - cycle / 0.5) : 0
                GiftBox(size: 24)
                    .rotationEffect(.degrees(reduceMotion ? 0 : wiggle), anchor: .bottom)
            }
        case .opened:
            GiftBox(size: 24)
                .grayscale(1)
                .opacity(0.35)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 7, weight: .heavy))
                        .foregroundStyle(DS.Swatch.keep.onFill)
                        .frame(width: 12, height: 12)
                        .background(Circle().fill(DS.Swatch.keep.fill))
                        .overlay(Circle().strokeBorder(DS.Palette.background, lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
        }
    }
}

#Preview("Progress") {
    VStack(spacing: 32) {
        SwipeDailyProgress(fraction: 0.15, count: "22 of 150", note: "128 more to the gift", gift: .locked)
        SwipeDailyProgress(fraction: 0.62, count: "93 of 150", note: "57 more to the gift", gift: .locked)
        SwipeDailyProgress(fraction: 1, count: "150 of 150", note: "Gift unlocked", gift: .ready)
        SwipeDailyProgress(fraction: 1, count: "150 of 150", note: "Gift opened", gift: .opened)
        SwipeDailyProgress(fraction: 0.4)
    }
    .padding(.vertical)
    .dsScreenBackground()
}
