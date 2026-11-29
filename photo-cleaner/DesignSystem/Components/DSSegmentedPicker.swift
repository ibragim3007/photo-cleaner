import SwiftUI

/// Segmented control with a glossy gradient indicator that glides between options.
struct DSSegmentedPicker<Value: Hashable, Label: View>: View {
    @Binding var selection: Value
    let options: [Value]
    var swatch: DS.Swatch = .ocean
    @ViewBuilder let label: (_ option: Value, _ isSelected: Bool) -> Label

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    guard !isSelected else { return }
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { selection = option }
                } label: {
                    label(option, isSelected)
                        .foregroundStyle(isSelected ? DS.Palette.textOnColor : DS.Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background {
                            if isSelected { indicator }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(DS.Spacing.xxs)
        .background {
            Capsule()
                .fill(DS.Palette.surfaceMuted)
                .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: 1))
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var indicator: some View {
        Capsule()
            .fill(swatch.gradient)
            .overlay {
                Capsule().fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .center))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 1))
            .shadow(color: swatch.glow.opacity(0.35), radius: 10, y: 5)
            .matchedGeometryEffect(id: "indicator", in: namespace)
    }
}
