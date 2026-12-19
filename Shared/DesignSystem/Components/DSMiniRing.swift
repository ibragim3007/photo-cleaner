import SwiftUI

/// Small flat progress ring for chips, rows and toolbars. Turns into a solid
/// badge with a check once complete.
struct DSMiniRing: View {
    var progress: Double
    var swatch: DS.Swatch = .ocean
    var lineWidth: CGFloat = 3.5
    /// Swatch used once the ring is full.
    var doneSwatch: DS.Swatch = .keep

    var body: some View {
        let value = min(max(progress, 0), 1)
        ZStack {
            if value >= 1 {
                Circle()
                    .fill(doneSwatch.fill)
                GeometryReader { geo in
                    Image(systemName: "checkmark")
                        .font(.system(size: geo.size.width * 0.46, weight: .heavy, design: .rounded))
                        .foregroundStyle(doneSwatch.onFill)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                .transition(.scale.combined(with: .opacity))
            } else {
                // `stroke`, not `surfaceMuted`: a thin track must read on any ground,
                // including muted chips.
                Circle()
                    .stroke(DS.Palette.stroke, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: max(0.0001, value))
                    .stroke(swatch.fill, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(value > 0 ? 1 : 0)
            }
        }
        .padding(value >= 1 ? 0 : lineWidth / 2)
        .animation(DS.Motion.standard, value: value)
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: DS.Spacing.l) {
        DSMiniRing(progress: 0).frame(width: 28, height: 28)
        DSMiniRing(progress: 0.3).frame(width: 28, height: 28)
        DSMiniRing(progress: 0.8, swatch: .sunset).frame(width: 28, height: 28)
        DSMiniRing(progress: 1).frame(width: 28, height: 28)
    }
    .padding()
}
