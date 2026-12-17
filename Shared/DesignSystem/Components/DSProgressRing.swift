import SwiftUI

/// Thick gradient ring with a soft glow, a bright tip and — while `isActive` —
/// a sheen that keeps travelling along the filled arc.
struct DSProgressRing<Center: View>: View {
    var progress: Double
    var swatch: DS.Swatch = .ocean
    var lineWidth: CGFloat = 14
    var isActive = true
    @ViewBuilder var center: () -> Center

    @State private var spin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let value = min(max(progress, 0), 1)
        let arc = Circle().trim(from: 0, to: max(0.0001, value))
        // A full ring has no end: mirror the colors so the last one flows back into the first
        // instead of meeting it in a hard seam at the top.
        let colors = value >= 0.999 ? swatch.colors + swatch.colors.reversed().dropFirst() : swatch.colors
        let gradient = AngularGradient(
            colors: colors,
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(max(1, 360 * value))
        )

        ZStack {
            Circle()
                .stroke(DS.Palette.textTertiary.opacity(0.18), lineWidth: lineWidth)

            // Glow.
            arc
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .blur(radius: lineWidth * 0.9)
                .opacity(0.55)

            arc
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))

            // Travelling sheen, clipped to the filled arc.
            if isActive, !reduceMotion {
                Circle()
                    .trim(from: 0, to: 0.12)
                    .stroke(
                        AngularGradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)], center: .center, startAngle: .degrees(0), endAngle: .degrees(43)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(spin ? 270 : -90))
                    .mask {
                        arc
                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .onAppear {
                        withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) { spin = true }
                    }
            }

            // Bright tip.
            GeometryReader { geo in
                let radius = min(geo.size.width, geo.size.height) / 2
                Circle()
                    .fill(.white)
                    .frame(width: lineWidth * 0.5, height: lineWidth * 0.5)
                    .shadow(color: .white.opacity(0.9), radius: 4)
                    .offset(y: -radius)
                    .rotationEffect(.degrees(360 * value))
                    .frame(width: geo.size.width, height: geo.size.height)
                    .opacity(value > 0.01 && value < 1 ? 1 : 0)
            }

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
    VStack(spacing: 32) {
        DSProgressRing(progress: progress, swatch: .grape, lineWidth: 16) {
            Text("\(Int(progress * 100))%").dsFont(DS.Typography.display)
        }
        .frame(width: 220, height: 220)
        Slider(value: $progress)
    }
    .padding(32)
}
