import SwiftUI

/// Small page indicator: the current page is a tinted pill, the rest are dots.
/// Says "there's more here, swipe" without words.
struct DSPageDots: View {
    let count: Int
    let index: Int
    var tint: Color = DS.Palette.accent

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { page in
                Capsule()
                    .fill(page == index ? AnyShapeStyle(tint) : AnyShapeStyle(DS.Palette.textTertiary.opacity(0.55)))
                    .frame(width: page == index ? 12 : 5, height: 5)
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
