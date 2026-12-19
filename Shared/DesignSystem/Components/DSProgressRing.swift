import SwiftUI

/// Thick flat progress ring: a muted track and a solid swatch arc with round caps.
struct DSProgressRing<Center: View>: View {
    var progress: Double
    var swatch: DS.Swatch = .ocean
    var lineWidth: CGFloat = 14
    /// Kept for API compatibility; the flat ring has no running effect.
    var isActive = true
    @ViewBuilder var center: () -> Center

    var body: some View {
        let value = min(max(progress, 0), 1)

        ZStack {
            Circle()
                .stroke(DS.Palette.surfaceMuted, lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: max(0.0001, value))
                .stroke(swatch.fill, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(value > 0 ? 1 : 0)

            center()
                .padding(lineWidth * 1.4)
        }
        .padding(lineWidth / 2)
        .animation(.smooth(duration: 0.35), value: value)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(Int((value * 100).rounded())) %")
    }
}

#Preview {
    @Previewable @State var progress = 0.35
    VStack(spacing: DS.Spacing.xxl) {
        DSProgressRing(progress: progress, swatch: .grape, lineWidth: 16) {
            Text("\(Int(progress * 100))%").dsFont(DS.Typography.display)
        }
        .frame(width: 220, height: 220)
        Slider(value: $progress)
    }
    .padding(DS.Spacing.xxl)
}
