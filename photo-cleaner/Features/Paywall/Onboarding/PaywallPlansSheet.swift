import SwiftUI

/// «Другие предложения»: every plan of the paywall to choose from, the best one picked already.
/// The purchase stays with `PaywallView`, which hands over the button and its notes.
struct PaywallPlansSheet<Footer: View>: View {
    let offer: PremiumOffer
    let selectedID: PremiumPlan.ID
    let onSelect: (PremiumPlan) -> Void
    @ViewBuilder let footer: () -> Footer

    @State private var height: CGFloat = 340

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            Text("Choose a plan")
                .dsFont(DS.Typography.title)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: DS.Spacing.xs) {
                ForEach(offer.paywallPlans.reversed()) { plan in
                    PaywallPlanRow(plan: plan, saving: offer.saving(of: plan), isSelected: plan.id == selectedID) {
                        onSelect(plan)
                    }
                }
            }

            VStack(spacing: DS.Spacing.s) { footer() }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.xxl)
        .padding(.bottom, DS.Spacing.m)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.sheet)
    }
}
