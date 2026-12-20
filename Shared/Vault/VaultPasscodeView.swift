import SwiftUI

// MARK: - Emblem

/// The vault's face: a flat indigo tile with a white padlock. Opens its shackle when `isOpen`.
struct VaultEmblem: View {
    var size: CGFloat = 88
    var isOpen = false

    var body: some View {
        DSGlyphView(glyph: isOpen ? .unlock : .lock, size: size * 0.52, weight: 0.12, color: DS.Swatch.vault.onFill)
            .contentTransition(.opacity)
            .frame(width: size, height: size)
            .dsTile(.vault, radius: size * 0.3)
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: isOpen)
            .accessibilityHidden(true)
    }
}

/// Small flat badge for vault lists: a custom glyph in the swatch's ink on its soft ground.
struct VaultGlyphBadge: View {
    let glyph: DSGlyph
    var swatch: DS.Swatch = .vault
    var size: CGFloat = 40

    var body: some View {
        DSGlyphView(glyph: glyph, size: size * 0.5, weight: 0.1, color: swatch.ink)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .fill(swatch.soft)
            )
            .accessibilityHidden(true)
    }
}

// MARK: - Code entry

/// What the screen decides about a fully typed code.
enum VaultCodeFeedback {
    /// Correct — dots flash green.
    case accept
    /// Wrong — dots shake and clear.
    case reject
    /// Taken, clear for the next step (e.g. «Повторите код»).
    case next
}

/// Title, four dots and a flat keypad. Calls `onComplete` once four digits are in.
struct VaultCodeEntry: View {
    let title: String
    var message: String?
    var messageIsError = false
    /// Face ID / Touch ID key in the keypad's bottom-left corner.
    var biometry: VaultPasscode.Biometry = .none
    var onBiometry: () -> Void = {}
    /// No input while the vault is paused after wrong codes.
    var isPaused = false
    let onComplete: (String) -> VaultCodeFeedback

    @State private var code = ""
    @State private var shakes = 0
    @State private var accepted = false

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            VStack(spacing: DS.Spacing.xs) {
                Text(title)
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .contentTransition(.opacity)
                Text(message ?? " ")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(messageIsError ? DS.Palette.Tint.delete : DS.Palette.textSecondary)
                    .contentTransition(.opacity)
                    .lineLimit(2, reservesSpace: true)
            }
            .multilineTextAlignment(.center)
            .animation(.smooth(duration: 0.25), value: title)
            .animation(.smooth(duration: 0.25), value: message)

            dots
                .modifier(ShakeEffect(shakes: CGFloat(shakes)))
                .animation(.linear(duration: 0.42), value: shakes)

            keypad
                .disabled(isPaused || accepted)
                .opacity(isPaused ? DS.Opacity.disabled : 1)
                .animation(DS.Motion.standard, value: isPaused)
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Dots

    private var dots: some View {
        HStack(spacing: DS.Spacing.l) {
            ForEach(0..<VaultPasscode.length, id: \.self) { index in
                let filled = index < code.count
                Circle()
                    .fill(accepted ? DS.Swatch.keep.fill : filled ? DS.Swatch.vault.fill : Color.clear)
                    .overlay {
                        Circle().strokeBorder(filled || accepted ? Color.clear : DS.Palette.textTertiary, lineWidth: DS.Line.emphasis)
                    }
                    .frame(width: 16, height: 16)
                    .scaleEffect(filled ? 1.1 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.55), value: filled)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(code.count) of \(VaultPasscode.length) digits entered")
    }

    // MARK: Keypad

    private let keySize: CGFloat = 76

    private var keypad: some View {
        VStack(spacing: DS.Spacing.m) {
            ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                HStack(spacing: DS.Spacing.xl) {
                    ForEach(row, id: \.self) { digitKey($0) }
                }
            }
            HStack(spacing: DS.Spacing.xl) {
                if biometry != .none {
                    sideKey(systemName: biometry.symbol, label: "\(biometry.title)") {
                        DSHaptics.shared.play(.tap)
                        onBiometry()
                    }
                } else {
                    Color.clear.frame(width: keySize, height: keySize)
                }
                digitKey(0)
                sideKey(systemName: "delete.left", label: "Delete", action: deleteLast)
                    .opacity(code.isEmpty ? 0 : 1)
                    .disabled(code.isEmpty)
                    .animation(.smooth(duration: 0.15), value: code.isEmpty)
            }
        }
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            type(digit)
        } label: {
            Text("\(digit)")
                .font(.system(size: 32, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: keySize, height: keySize)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.92))
        .accessibilityLabel("\(digit)")
    }

    private func sideKey(systemName: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: keySize, height: keySize)
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.88))
        .accessibilityLabel(label)
    }

    // MARK: Input

    private func type(_ digit: Int) {
        guard code.count < VaultPasscode.length else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        code.append(String(digit))
        guard code.count == VaultPasscode.length else { return }

        let entered = code
        // Let the last dot fill before reacting.
        Task {
            try? await Task.sleep(for: .milliseconds(140))
            switch onComplete(entered) {
            case .accept:
                DSHaptics.shared.play(.keep)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { accepted = true }
            case .reject:
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                shakes += 1
                try? await Task.sleep(for: .milliseconds(320))
                withAnimation(.smooth(duration: 0.2)) { code = "" }
            case .next:
                try? await Task.sleep(for: .milliseconds(120))
                withAnimation(.smooth(duration: 0.2)) { code = "" }
            }
        }
    }

    private func deleteLast() {
        guard !code.isEmpty else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.4)
        code.removeLast()
    }
}

/// Side-to-side wobble: three decaying swings per `shakes` step.
private struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let phase = shakes - shakes.rounded(.down)
        let offset = sin(phase * .pi * 6) * 14 * (1 - phase)
        return ProjectionTransform(CGAffineTransform(translationX: offset, y: 0))
    }
}

#Preview {
    VStack {
        VaultEmblem()
        VaultCodeEntry(title: "Enter passcode", message: "To open your vault", biometry: .faceID) { _ in .reject }
    }
    .padding()
    .dsScreenBackground()
}
