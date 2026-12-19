import SwiftUI

/// Flat switch: a muted track that fills with the swatch color when on, and a white
/// knob with a hairline edge that stretches while pressed and springs across.
///
/// The knob is white in both themes (like the system switch) so it reads on the dark
/// muted track as well as on the colored one.
///
/// VoiceOver sees a standard toggle.
struct DSToggle: View {
    @Binding var isOn: Bool
    var swatch: DS.Swatch = .ocean
    var accessibilityLabel: String = ""

    @State private var isPressed = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale

    private let width: CGFloat = 52
    private let height: CGFloat = 32
    private let inset: CGFloat = 2.5

    var body: some View {
        let knob = height - inset * 2
        let stretch: CGFloat = isPressed ? 7 : 0

        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? swatch.fill : DS.Palette.surfaceMuted)

            Capsule()
                .fill(DS.Palette.textOnColor)
                .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: 1 / displayScale))
                .frame(width: knob + stretch, height: knob)
                .padding(inset)
        }
        .frame(width: width, height: height)
        .opacity(isEnabled ? 1 : DS.Opacity.disabled)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressed else { return }
                    withAnimation(DS.Motion.press) { isPressed = true }
                }
                .onEnded { value in
                    // A flick toward a side sets that side; a tap flips.
                    let target = abs(value.translation.width) > 8 ? value.translation.width > 0 : !isOn
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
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
    VStack(spacing: DS.Spacing.xl) {
        DSToggle(isOn: $isOn, swatch: .sky)
        DSToggle(isOn: .constant(false), swatch: .grape)
    }
    .padding(40)
    .dsScreenBackground()
}
