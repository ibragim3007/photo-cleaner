import SwiftUI

// MARK: - Counting number

/// A byte figure that counts up when its value animates: «0 МБ» → «11 ГБ».
struct CountingBytesText: View, Animatable {
    var bytes: Double

    var animatableData: Double {
        get { bytes }
        set { bytes = newValue }
    }

    var body: some View {
        Text(DS.Format.bytes(Int64(bytes)))
            .monospacedDigit()
    }
}

// MARK: - Plan radio

/// The plan's selection mark: an empty ring, or a blue check.
struct PaywallPlanRadio: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(DS.Palette.stroke, lineWidth: DS.Line.emphasis)
                .opacity(isSelected ? 0 : 1)
            Circle()
                .fill(DS.Palette.accent)
                .scaleEffect(isSelected ? 1 : 0.3)
                .opacity(isSelected ? 1 : 0)
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(DS.Palette.onAccent)
                .scaleEffect(isSelected ? 1 : 0.2)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: 22, height: 22)
    }
}
