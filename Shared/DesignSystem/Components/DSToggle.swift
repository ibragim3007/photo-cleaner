import SwiftUI

/// Glossy switch: gradient track with sheen when on, a glass knob that
/// stretches while pressed and springs across, and a selection tick.
///
/// VoiceOver sees a standard toggle.
struct DSToggle: View {
    @Binding var isOn: Bool
    var swatch: DS.Swatch = .ocean
    var accessibilityLabel: String = ""

    @State private var isPressed = false
    @Environment(\.isEnabled) private var isEnabled

    private let width: CGFloat = 54
    private let height: CGFloat = 32
    private let inset: CGFloat = 3

    var body: some View {
        let knob = height - inset * 2
        let stretch: CGFloat = isPressed ? 7 : 0

        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(DS.Palette.surfaceMuted)
                .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: 1))

            Capsule()
                .fill(swatch.gradient)
                .overlay {
                    Capsule().fill(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0)], startPoint: .top, endPoint: .center))
                }
                .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: swatch.glow.opacity(0.35), radius: 8, y: 3)
                .opacity(isOn ? 1 : 0)

            Capsule()
                .fill(.white)
                .overlay(Capsule().fill(LinearGradient(colors: [.white, Color(hex: 0xE6EBFA)], startPoint: .top, endPoint: .bottom)))
                .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                .frame(width: knob + stretch, height: knob)
                .padding(inset)
        }
        .frame(width: width, height: height)
        .opacity(isEnabled ? 1 : 0.4)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressed else { return }
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { isPressed = true }
                }
                .onEnded { value in
                    // A flick toward a side sets that side; a tap flips.
                    let target = abs(value.translation.width) > 8 ? value.translation.width > 0 : !isOn
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.68)) {
                        isPressed = false
                        isOn = target
                    }
                }
        )
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityRepresentation {
            Toggle(accessibilityLabel, isOn: $isOn)
        }
    }
}

#Preview {
    @Previewable @State var isOn = true
    VStack(spacing: 24) {
        DSToggle(isOn: $isOn, swatch: .sky)
        DSToggle(isOn: .constant(false), swatch: .grape)
    }
    .padding(40)
}
