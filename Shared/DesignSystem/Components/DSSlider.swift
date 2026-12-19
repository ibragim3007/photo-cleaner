import SwiftUI

/// Flat slider: muted track, solid swatch fill, white thumb with a thin edge,
/// step dots inside the track, a value bubble while dragging, rubber-band
/// stretch past the ends and a haptic tick on every step.
///
/// VoiceOver sees a standard adjustable slider.
struct DSSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double = 0.05
    var swatch: DS.Swatch = .ocean
    /// Values (inside `range`) that get a dot in the track.
    var marks: [Double] = []
    var accessibilityLabel: String = ""
    var valueText: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }

    @State private var isDragging = false
    /// Signed overshoot past either end, in points (rubber band).
    @State private var overshoot: CGFloat = 0
    @Environment(\.isEnabled) private var isEnabled

    private let trackHeight: CGFloat = 10
    private let thumbSize: CGFloat = 30
    private let height: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let usable = max(1, width - thumbSize)
            let thumbX = thumbSize / 2 + usable * fraction(of: value)

            ZStack(alignment: .leading) {
                track
                fill(to: thumbX)
                dots(usable: usable, thumbX: thumbX)

                thumb
                    .position(x: thumbX, y: height / 2)

                bubble
                    .position(x: thumbX, y: height / 2 - 40)
                    .opacity(isDragging ? 1 : 0)
                    .scaleEffect(isDragging ? 1 : 0.6, anchor: .bottom)
                    .offset(y: isDragging ? 0 : 10)
            }
            .frame(width: width, height: height)
            .scaleEffect(x: 1 + abs(overshoot) / width, anchor: overshoot < 0 ? .trailing : .leading)
            .contentShape(Rectangle())
            .gesture(drag(width: width, usable: usable))
        }
        .frame(height: height)
        .opacity(isEnabled ? 1 : DS.Opacity.disabled)
        .sensoryFeedback(.selection, trigger: value)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isDragging)
        .accessibilityRepresentation {
            Slider(value: $value, in: range, step: step) { Text(accessibilityLabel) }
                .accessibilityValue(valueText(value))
        }
    }

    // MARK: Parts

    private var track: some View {
        Capsule()
            .fill(DS.Palette.surfaceMuted)
            .frame(height: trackHeight)
    }

    private func fill(to x: CGFloat) -> some View {
        Capsule()
            .fill(swatch.fill)
            .frame(width: max(trackHeight, x + trackHeight / 2), height: trackHeight)
    }

    private func dots(usable: CGFloat, thumbX: CGFloat) -> some View {
        ForEach(marks, id: \.self) { mark in
            let x = thumbSize / 2 + usable * fraction(of: mark)
            Circle()
                .fill(x <= thumbX ? swatch.onFill : DS.Palette.textTertiary)
                .frame(width: 4, height: 4)
                .position(x: x, y: height / 2)
        }
    }

    /// White in both themes, like the system thumb; the `stroke` edge keeps it
    /// visible on a white card.
    private var thumb: some View {
        Circle()
            .fill(DS.Palette.textOnColor)
            .overlay(Circle().strokeBorder(DS.Palette.stroke, lineWidth: 1))
            .frame(width: thumbSize, height: thumbSize)
            .scaleEffect(isDragging ? 1.1 : 1)
    }

    private var bubble: some View {
        Text(valueText(value))
            .dsFont(DS.Typography.caption)
            .fontWeight(.bold)
            .monospacedDigit()
            .contentTransition(.numericText(value: value))
            .foregroundStyle(swatch.onFill)
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, 6)
            .background(Capsule().fill(swatch.fill))
            .fixedSize()
            .animation(.snappy(duration: 0.18), value: value)
    }

    // MARK: Gesture

    private func drag(width: CGFloat, usable: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if !isDragging { isDragging = true }
                let x = gesture.location.x - thumbSize / 2
                let raw = x / usable
                let clamped = min(max(raw, 0), 1)

                // Rubber band: resist a little past the ends.
                let past = raw < 0 ? x : (raw > 1 ? x - usable : 0)
                overshoot = past == 0 ? 0 : (past > 0 ? 1 : -1) * min(abs(past) * 0.12, 10)

                let span = range.upperBound - range.lowerBound
                var next = range.lowerBound + Double(clamped) * span
                if step > 0 { next = (next / step).rounded() * step }
                next = min(max(next, range.lowerBound), range.upperBound)
                if abs(next - value) > .ulpOfOne {
                    withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.86)) { value = next }
                }
            }
            .onEnded { _ in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) {
                    isDragging = false
                    overshoot = 0
                }
            }
    }

    private func fraction(of value: Double) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(max((value - range.lowerBound) / span, 0), 1))
    }
}

#Preview {
    @Previewable @State var value = 0.5
    VStack(spacing: 40) {
        Text(DS.Format.reduction(value)).dsFont(DS.Typography.display)
        DSSlider(value: $value, range: 0.1...0.9, swatch: .grape, marks: [0.1, 0.3, 0.5, 0.7, 0.9], valueText: DS.Format.reduction)
    }
    .padding(32)
}
