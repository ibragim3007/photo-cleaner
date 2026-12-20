import SwiftUI

/// «Не ждите до завтра»: a flat card that opens the paywall when the free portion is out.
struct PremiumUpsellCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                DSGlyphView(glyph: .gem, size: 22, weight: 0.1, color: DS.Swatch.gold.onFill)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(DS.Swatch.gold.fill))

                VStack(alignment: .leading, spacing: 1) {
                    Text("Don't wait until tomorrow")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("Remove the limit with Premium")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(DS.Spacing.s)
            .dsSurface(radius: DS.Radius.l)
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityLabel("Don't wait until tomorrow. Remove the limit with Premium")
    }
}

/// Small gold lock on a Premium-only control.
struct PremiumLockBadge: View {
    var size: CGFloat = 24

    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(DS.Swatch.gold.onFill)
            .frame(width: size, height: size)
            .background(Circle().fill(DS.Swatch.gold.fill))
            .accessibilityLabel("Premium")
    }
}

#Preview {
    VStack(spacing: DS.Spacing.l) {
        PremiumUpsellCard {}
        PremiumLockBadge()
    }
    .padding()
}
