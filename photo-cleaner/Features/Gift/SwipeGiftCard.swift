import SwiftUI

/// The card on top of Home while today's gift waits: the one solid-color card on the screen,
/// with a sweeping shine and a flat gift box that bobs and now and then wiggles. A tap opens it (`SwipeGiftReveal`).
struct SwipeGiftCard: View {
    let gift: SwipeGift
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The gift's color.
    static let swatch = DS.Swatch.sunset
    /// Deep coral keeps the white lettering legible on the dark theme’s gift card.
    private static let deepCoral = Color(hex: 0xBF2350)

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.m) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    tag

                    Text(title)
                        .dsFont(DS.Typography.cardTitle)
                        .foregroundStyle(Self.swatch.onFill)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(subtitle)
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(Self.swatch.onFill.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)

                    openPill
                        .padding(.top, DS.Spacing.xxs)
                }

                Spacer(minLength: 0)

                box
            }
            .padding(DS.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(colorScheme == .dark ? Self.deepCoral : Self.swatch.fill))
            .overlay {
                if colorScheme == .light {
                    DSShine(sweep: 1.1, rest: 2.4).clipShape(shape)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityHint("Open the gift")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Copy

    private var title: String {
        gift.isWelcome ? String(localized: "A gift for you") : String(localized: "Today's swipes")
    }

    private var subtitle: String {
        if gift.isWelcome { return String(localized: "Swipes to get you started") }
        if gift.streakDay > 1 {
            return String(localized: "Your streak continues, so you get more today")
        }
        return String(localized: "Come back every day to get more")
    }

    // MARK: Parts

    private var tag: some View {
        HStack(spacing: DS.Spacing.xxs) {
            Image(systemName: gift.streakDay > 1 ? "flame.fill" : "gift.fill")
                .font(.system(size: 11, weight: .bold))
            Text(gift.streakDay > 1 ? "Day \(gift.streakDay)" : "Gift")
        }
        .dsFont(DS.Typography.overline)
        .foregroundStyle(Self.swatch.onFill.opacity(0.85))
    }

    private var openPill: some View {
        HStack(spacing: 6) {
            Text("Open")
            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .heavy))
        }
        .font(.system(size: 15, weight: .heavy, design: .rounded))
        // The pill is white in both themes: the dark theme's light-pink ink washes out on it.
        .foregroundStyle(Self.deepCoral)
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.xs)
        .background(Capsule().fill(.white))
    }

    /// The box bobs; every few seconds it gives an impatient wiggle.
    private var box: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            let bob = sin(t * 2.1) * 3
            // A wiggle burst in the first 0.6 s of every 3.2 s.
            let cycle = t.truncatingRemainder(dividingBy: 3.2)
            let wiggle = cycle < 0.6 ? sin(cycle * 30) * 9 * (1 - cycle / 0.6) : 0

            GiftBox(size: 84)
                .rotationEffect(.degrees(wiggle), anchor: .bottom)
                .offset(y: bob)
        }
        .frame(width: 104, height: 104)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(.white)
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        SwipeGiftCard(gift: SwipeGift(base: 100, streakBonus: 0, welcomeBonus: 50, streakDay: 1)) {}
        SwipeGiftCard(gift: SwipeGift(base: 100, streakBonus: 50, welcomeBonus: 0, streakDay: 3)) {}
    }
    .padding()
    .dsScreenBackground()
}
