import SwiftUI

/// The bright card on top of Home while today's gift waits: a glossy box that bobs and
/// wiggles, sparkles, a sweeping shine. A tap opens it (`SwipeGiftReveal`).
struct SwipeGiftCard: View {
    let gift: SwipeGift
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    /// Coral → hot pink → violet.
    static let swatch = DS.Swatch(colors: [Color(hex: 0xFF9A5C), Color(hex: 0xFF4F8B), Color(hex: 0x7B4DFF)])

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    tag

                    Text(title)
                        .dsFont(DS.Typography.title)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(subtitle)
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(.white.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)

                    openPill
                        .padding(.top, DS.Spacing.xxs)
                }

                Spacer(minLength: 0)

                box
                    .frame(width: 112, height: 112)
            }
            .padding(DS.Spacing.l)
            .padding(.trailing, -DS.Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { background }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            }
            .overlay { DSShine(sweep: 1.1, rest: 2.4).clipShape(shape) }
            .shadow(color: Self.swatch.colors[1].opacity(0.45), radius: 22, y: 12)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityHint("Открыть подарок")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Copy

    private var title: String {
        gift.isWelcome ? "Для вас подарок" : "Свайпы на сегодня"
    }

    private var subtitle: String {
        if gift.isWelcome { return "Внутри свайпы для старта" }
        if gift.streakDay > 1 {
            return "Серия продолжается — сегодня больше"
        }
        return "Заходите каждый день — их станет больше"
    }

    // MARK: Parts

    private var tag: some View {
        HStack(spacing: 5) {
            if gift.streakDay > 1 {
                Image(systemName: "flame.fill")
                    .font(.system(size: 11, weight: .bold))
                Text("День \(gift.streakDay)")
            } else {
                DSSparkle()
                    .fill(.white)
                    .frame(width: 11, height: 11)
                Text("Подарок")
            }
        }
        .dsFont(DS.Typography.overline)
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 5)
        .background(Capsule().fill(.white.opacity(0.22)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
    }

    private var openPill: some View {
        HStack(spacing: 6) {
            Text("Открыть")
            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .heavy))
        }
        .font(.system(size: 15, weight: .bold, design: .rounded))
        .foregroundStyle(Self.swatch.colors[1])
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.xs)
        .background(Capsule().fill(.white))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
    }

    /// The box bobs; every few seconds it gives an impatient wiggle.
    private var box: some View {
        ZStack {
            Circle()
                .fill(Color(hex: 0xFFE28A).opacity(0.55))
                .frame(width: 96, height: 96)
                .blur(radius: 22)

            TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { context in
                let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                let bob = sin(t * 2.1) * 4
                // A wiggle burst in the first 0.6 s of every 3.2 s.
                let cycle = t.truncatingRemainder(dividingBy: 3.2)
                let wiggle = cycle < 0.6 ? sin(cycle * 30) * 9 * (1 - cycle / 0.6) : 0

                GiftBox(size: 100)
                    .rotationEffect(.degrees(wiggle), anchor: .bottom)
                    .offset(y: bob)
                    .shadow(color: Color(hex: 0x5A1A6B).opacity(0.35), radius: 10, y: 8)
            }

            sparkle(size: 14, x: -44, y: -38, delay: 0)
            sparkle(size: 10, x: 46, y: -30, delay: 0.7)
            sparkle(size: 8, x: 40, y: 40, delay: 1.3)
        }
    }

    private func sparkle(size: CGFloat, x: CGFloat, y: CGFloat, delay: Double) -> some View {
        DSSparkle()
            .fill(.white)
            .frame(width: size, height: size)
            .shadow(color: .white, radius: 4)
            .phaseAnimator([0.2, 1.0, 0.2]) { star, phase in
                star.scaleEffect(reduceMotion ? 1 : phase).opacity(reduceMotion ? 0.8 : phase)
            } animation: { _ in .easeInOut(duration: 0.9).delay(delay * 0.3) }
            .offset(x: x, y: y)
    }

    private var background: some View {
        ZStack {
            Self.swatch.gradient
            // Light bloom behind the box.
            RadialGradient(
                colors: [Color(hex: 0xFFD25E).opacity(0.55), .clear],
                center: .init(x: 0.82, y: 0.45), startRadius: 0, endRadius: 170
            )
            // Glass sheen on the upper half.
            LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center)
            // Faint sparkle dust.
            Canvas { canvas, size in
                let dots: [(CGFloat, CGFloat, CGFloat)] = [
                    (0.08, 0.2, 2), (0.3, 0.12, 1.5), (0.52, 0.85, 2), (0.6, 0.18, 1.2),
                    (0.44, 0.4, 1.4), (0.18, 0.88, 1.6), (0.92, 0.12, 1.8), (0.7, 0.9, 1.2),
                ]
                for (x, y, r) in dots {
                    canvas.fill(Path(ellipseIn: CGRect(x: x * size.width, y: y * size.height, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.55)))
                }
            }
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
