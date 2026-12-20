import SwiftUI

/// Seven days of a streak as a path of coins: how many swipes each day brings,
/// the days already behind, today the biggest. Shows at a glance how to earn more.
/// Flat: gold coins for the days reached, muted ones ahead.
struct SwipeStreakLadder: View {
    /// Today's day of the streak, from 1; past 7 it stays on the last coin.
    let today: Int

    @State private var limits = SwipeLimits.shared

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
                        .fill(GiftBox.ribbon.fill)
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
            Circle()
                .fill(isToday || isPast ? GiftBox.ribbon.fill : DS.Palette.surfaceMuted)
                .frame(width: side, height: side)

            if isPast {
                Image(systemName: "flame.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(GiftBox.ribbon.onFill)
            } else {
                Text("\(amount)")
                    .font(.system(size: isToday ? 15 : 11, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(.horizontal, 3)
                    .foregroundStyle(isToday ? GiftBox.ribbon.onFill : secondaryText)
                    .frame(width: side)
            }
        }
    }

    private var trackColor: Color { DS.Palette.surfaceMuted }
    private var primaryText: Color { DS.Palette.textPrimary }
    private var secondaryText: Color { DS.Palette.textSecondary }

    private var accessibilityText: String {
        let steps = SwipeLimits.tierDays.map { day in
            day == 7
                ? String(localized: "day 7 and on: \(limits.dailyPortion(streakDay: day))")
                : String(localized: "day \(day): \(limits.dailyPortion(streakDay: day))")
        }
        return String(localized: "Streak: today is day \(today).") + " " + steps.joined(separator: ", ")
    }
}

#Preview {
    VStack(spacing: 30) {
        SwipeStreakLadder(today: 1)
        SwipeStreakLadder(today: 3)
        SwipeStreakLadder(today: 9)
    }
    .padding()
    .dsScreenBackground()
}
