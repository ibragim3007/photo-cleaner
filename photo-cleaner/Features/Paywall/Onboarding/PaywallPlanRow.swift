import SwiftUI

/// One plan, the width of the screen: the name and what a week comes to on the left,
/// the price that gets charged, big, on the right. Without an `action` it's the only offer
/// on screen: no radio, nothing to tap.
struct PaywallPlanRow: View {
    let plan: PremiumPlan
    /// How much cheaper a week is than on the other plan: 0.91 for the year. Shown only next to
    /// that plan: a saving needs something to be measured against.
    var saving: Double = 0
    var isSelected = true
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { row }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.98))
                .animation(DS.Motion.standard, value: isSelected)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        } else {
            row.accessibilityElement(children: .combine)
        }
    }

    private var row: some View {
        HStack(spacing: DS.Spacing.s) {
            if action != nil { PaywallPlanRadio(isSelected: isSelected) }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: DS.Spacing.xs) {
                    Text(plan.period.title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    // Below a percent there's nothing to show off.
                    if saving >= 0.01 {
                        Text(DS.Format.reduction(saving))
                            .dsFont(DS.Typography.caption)
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundStyle(DS.Swatch.keep.onFill)
                            .padding(.horizontal, DS.Spacing.xs)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(DS.Swatch.keep.fill))
                    }
                }
                if plan.period != .week {
                    Text("\(plan.weeklyPriceText) per week")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }

            Spacer(minLength: DS.Spacing.xs)

            VStack(alignment: .trailing, spacing: 0) {
                Text(plan.priceText)
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(plan.period.billingSuffix)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, DS.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: Self.height)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(isSelected ? DS.Palette.accentSoft : DS.Palette.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .strokeBorder(
                    isSelected ? DS.Palette.accent : DS.Palette.hairline,
                    lineWidth: isSelected ? DS.Line.emphasis : DS.Line.hairline
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
    }

    static let height: CGFloat = 64

    /// Where a row stands while the plans load: same size, quiet.
    static var placeholder: some View {
        RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
            .fill(DS.Palette.surfaceMuted)
            .frame(height: height)
    }
}

#Preview {
    VStack {
        PaywallPlanRow(plan: PremiumOffer.demo.best, saving: 0.94, isSelected: true) {}
        PaywallPlanRow(plan: PremiumOffer.demo.lead, saving: 0, isSelected: false) {}
        PaywallPlanRow(plan: PremiumOffer.demo.best)
        PaywallPlanRow.placeholder
    }
    .padding()
}
