import SwiftUI

/// Seven days of a streak as a path of coins: how many swipes each day brings,
/// the days already behind, today glowing. Shows at a glance how to earn more.
struct SwipeStreakLadder: View {
    /// Today's day of the streak, from 1; past 7 it stays on the last coin.
    let today: Int
    /// On the dark gift stage rather than an ordinary screen.
    var onDark = false

    @State private var limits = SwipeLimits.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var current: Int { min(max(today, 1), 7) }

    var body: some View {
        VStack(spacing: DS.Spacing.s) {
            GeometryReader { geo in
                let spacing = geo.size.width / 7
                ZStack(alignment: .leading) {
                    // The road between the coins, lit up to today.
                    Capsule()
                        .fill(trackColor)
                        .frame(height: 4)
                        .padding(.horizontal, spacing / 2)
                    Capsule()
                        .fill(GiftBox.ribbon.gradient)
                        .frame(width: max(0, spacing * CGFloat(current - 1)), height: 4)
                        .padding(.leading, spacing / 2)

                    HStack(spacing: 0) {
                        ForEach(1...7, id: \.self) { day in
                            coin(day: day)
                                .frame(width: spacing)
                        }
                    }
                }
                .frame(height: geo.size.height)
            }
            .frame(height: 58)

            HStack(spacing: 0) {
                ForEach(1...7, id: \.self) { day in
                    Text(day == 7 ? "7+" : "\(day)")
                        .font(.system(size: 11, weight: day == current ? .heavy : .semibold, design: .rounded))
                        .foregroundStyle(day == current ? primaryText : secondaryText)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func coin(day: Int) -> some View {
        let amount = limits.dailyPortion(streakDay: day)
        let isToday = day == current
        let isPast = day < current
        let side: CGFloat = isToday ? 46 : 34

        return ZStack {
            if isToday {
                Circle()
                    .fill(Color(hex: 0xFFD25E).opacity(0.45))
                    .frame(width: side + 14, height: side + 14)
                    .blur(radius: 8)
                    .phaseAnimator([false, true]) { glow, on in
                        glow.scaleEffect(on && !reduceMotion ? 1.15 : 0.95)
                    } animation: { _ in .easeInOut(duration: 1.1) }
            }
            Circle()
                .fill(isToday || isPast ? AnyShapeStyle(GiftBox.ribbon.gradient) : AnyShapeStyle(coinIdle))
                .overlay {
                    Circle().strokeBorder(.white.opacity(isToday ? 0.8 : 0.35), lineWidth: isToday ? 2 : 1)
                }
                .shadow(color: isToday ? Color(hex: 0xFF8F3D).opacity(0.5) : .clear, radius: 8, y: 3)
                .frame(width: side, height: side)

            if isPast {
                Image(systemName: "flame.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: 0x8A3A00))
            } else {
                Text("\(amount)")
                    .font(.system(size: isToday ? 15 : 11, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(.horizontal, 3)
                    .foregroundStyle(isToday ? Color(hex: 0x4A2A00) : secondaryText)
                    .frame(width: side)
            }
        }
    }

    private var trackColor: Color { onDark ? .white.opacity(0.18) : DS.Palette.hairline }
    private var coinIdle: Color { onDark ? .white.opacity(0.12) : DS.Palette.surfaceMuted }
    private var primaryText: Color { onDark ? .white : DS.Palette.textPrimary }
    private var secondaryText: Color { onDark ? .white.opacity(0.7) : DS.Palette.textSecondary }

    private var accessibilityText: String {
        let steps = SwipeLimits.tierDays.map { day in
            "день \(day == 7 ? "7 и дальше" : "\(day)") — \(limits.dailyPortion(streakDay: day))"
        }
        return "Серия: сегодня день \(today). " + steps.joined(separator: ", ")
    }
}

#Preview {
    VStack(spacing: 30) {
        SwipeStreakLadder(today: 1)
        SwipeStreakLadder(today: 3)
        SwipeStreakLadder(today: 9, onDark: true)
            .padding()
            .background(Color(hex: 0x1A1030))
    }
    .padding()
}
