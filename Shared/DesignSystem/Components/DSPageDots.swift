import SwiftUI

/// Small page indicator: the current page is a tinted pill, the rest are dots.
/// Says "there's more here, swipe" without words.
struct DSPageDots: View {
    let count: Int
    let index: Int
    var tint: Color = DS.Palette.accent
    var inactiveTint: Color = DS.Palette.stroke

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            ForEach(0..<count, id: \.self) { page in
                Capsule()
                    .fill(page == index ? tint : inactiveTint)
                    .frame(width: page == index ? 14 : 6, height: 6)
            }
        }
        .animation(DS.Motion.standard, value: index)
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: DS.Spacing.m) {
        DSPageDots(count: 3, index: 0)
        DSPageDots(count: 4, index: 2, tint: DS.Palette.Tint.lagoon)
    }
    .padding()
}
