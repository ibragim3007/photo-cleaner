import SwiftUI

/// Quiet link under a finished deck: brings kept photos or videos back into future decks.
/// Asks first, since it undoes every "keep" made so far.
struct KeptRestoreButton: View {
    let count: Int
    /// What is kept, in a form that works after a number: «фото», «видео».
    let noun: String
    let onRestore: () -> Void

    @State private var isConfirming = false

    var body: some View {
        Button {
            DSHaptics.shared.play(.tap)
            isConfirming = true
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .bold))
                Text("Вернуть оставленные · \(count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(DS.Palette.textSecondary)
            .padding(.horizontal, DS.Spacing.m)
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityLabel("Вернуть оставленные \(noun): \(count)")
        .alert("Вернуть оставленные \(noun)?", isPresented: $isConfirming) {
            Button("Вернуть") {
                DSHaptics.shared.play(.undo)
                onRestore()
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("\(count) \(noun) снова будут попадаться в колоде")
        }
    }
}
