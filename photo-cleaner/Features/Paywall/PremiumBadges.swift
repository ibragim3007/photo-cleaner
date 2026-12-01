import SwiftUI

/// «Не ждите до завтра»: a glossy row that opens the paywall when the free portion is out.
struct PremiumUpsellCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                DSGlyphView(glyph: .gem, size: 22, weight: 0.1, style: AnyShapeStyle(.white))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.white.opacity(0.2)))

                VStack(alignment: .leading, spacing: 1) {
                    Text("Не ждите до завтра")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textOnColor)
                    Text("Снимите лимит с Премиум")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textOnColor.opacity(0.85))
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(DS.Palette.textOnColor.opacity(0.85))
            }
            .padding(DS.Spacing.s)
            // Amber, not gold: white text needs the darker end to stay readable.
            .dsGlossy(.amber, radius: DS.Radius.l)
            .overlay { DSShine(sweep: 1.2, rest: 3).clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)) }
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityLabel("Не ждите до завтра. Снимите лимит с Премиум")
    }
}

/// Small gold lock on a Premium-only control.
struct PremiumLockBadge: View {
    var size: CGFloat = 24

    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(DS.Swatch.gold.gradient)
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: DS.Swatch.gold.glow.opacity(0.35), radius: 6, y: 3)
            }
            .accessibilityLabel("Премиум")
    }
}

#Preview {
    VStack(spacing: DS.Spacing.l) {
        PremiumUpsellCard {}
        PremiumLockBadge()
    }
    .padding()
}
