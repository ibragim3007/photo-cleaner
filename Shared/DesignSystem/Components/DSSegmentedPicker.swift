import SwiftUI

/// Segmented control: a muted capsule track with a solid swatch indicator that glides between options.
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
                    withAnimation(DS.Motion.standard) { selection = option }
                } label: {
                    label(option, isSelected)
                        .foregroundStyle(isSelected ? swatch.onFill : DS.Palette.textSecondary)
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
        .background(Capsule().fill(DS.Palette.surfaceMuted))
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var indicator: some View {
        Capsule()
            .fill(swatch.fill)
            .matchedGeometryEffect(id: "indicator", in: namespace)
    }
}
