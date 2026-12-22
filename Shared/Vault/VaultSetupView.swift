import SwiftUI

/// First visit: what the vault does, a 4-digit code (twice), then Face ID.
/// Used by the app (from the first «Спрятать» or the home card) and by the share extension.
struct VaultSetupView: View {
    /// Line under the title on the intro, e.g. why setup came up now.
    var context: String? = nil
    let onFinish: (_ completed: Bool) -> Void

    private enum Step: Hashable { case intro, create, confirm, biometrics }

    @State private var step: Step = .intro
    @State private var firstCode = ""
    @State private var mismatch = false
    @State private var lock = VaultLock.shared

    var body: some View {
        ZStack {
            switch step {
            case .intro: intro.transition(stepTransition)
            case .create, .confirm: codeStep.transition(stepTransition)
            case .biometrics: biometricsStep.transition(stepTransition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) { closeButton }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
        .dsScreenBackground()
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: step)
    }

    private var stepTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private var closeButton: some View {
        Button {
            DSHaptics.shared.play(.tap)
            if step == .confirm {
                step = .create
            } else if step == .create {
                step = .intro
            } else {
                onFinish(false)
            }
        } label: {
            Image(systemName: step == .intro ? "xmark" : "chevron.left")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .accessibilityLabel(step == .intro ? "Close" : "Back")
        .padding(.top, DS.Spacing.s)
        .opacity(step == .biometrics ? 0 : 1)
    }

    // MARK: Intro

    private var intro: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer(minLength: DS.Spacing.xxl)

            VaultEmblem(size: 104)
                .dsAppear(index: 0)

            VStack(spacing: DS.Spacing.xs) {
                Text("Vault")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(context ?? String(localized: "Private photos and videos behind a passcode"))
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .dsAppear(index: 1)

            VStack(alignment: .leading, spacing: DS.Spacing.l) {
                point(.lock, "Encrypted on this iPhone", "Only your passcode or Face ID can open the vault")
                point(.trash, "Gone from your library", "iOS keeps the original in Recently Deleted for 30 days")
                point(.restore, "Back in one tap", "Any photo can go back to your library")
            }
            .padding(DS.Spacing.l)
            .dsSurface()
            .dsAppear(index: 2)

            Spacer()

            Button("Create a Passcode") {
                DSHaptics.shared.play(.tap)
                step = .create
            }
            .buttonStyle(DSPrimaryButtonStyle())
            .dsAppear(index: 3)
        }
    }

    private func point(_ glyph: DSGlyph, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            VaultGlyphBadge(glyph: glyph)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Code

    private var codeStep: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer(minLength: DS.Spacing.xl)
            VaultEmblem(size: 64)
            VaultCodeEntry(
                title: step == .create ? String(localized: "Create a passcode") : String(localized: "Repeat the passcode"),
                message: mismatch ? String(localized: "Passcodes didn't match. Try again") : step == .create ? String(localized: "4 digits to open your vault") : String(localized: "Just to be sure"),
                messageIsError: mismatch,
                onComplete: codeEntered
            )
            .id(step)
            Spacer(minLength: 0)
        }
    }

    private func codeEntered(_ code: String) -> VaultCodeFeedback {
        if step == .create {
            firstCode = code
            mismatch = false
            step = .confirm
            return .next
        }
        guard code == firstCode else {
            mismatch = true
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                step = .create
            }
            return .reject
        }
        Task {
            try? await Task.sleep(for: .milliseconds(380))
            if lock.biometry == .none {
                finish(biometrics: false)
            } else {
                step = .biometrics
            }
        }
        return .accept
    }

    // MARK: Biometrics

    private var biometricsStep: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()
            Image(systemName: lock.biometry.symbol)
                .font(.system(size: 54, weight: .regular))
                .foregroundStyle(DS.Swatch.vault.onFill)
                .frame(width: 104, height: 104)
                .dsTile(.vault, radius: 104 * 0.3)
            VStack(spacing: DS.Spacing.xs) {
                Text("Unlock with \(lock.biometry.title)?")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Faster than a passcode. Your passcode still works as a backup")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            Spacer()
            VStack(spacing: DS.Spacing.s) {
                Button("Turn On \(lock.biometry.title)") {
                    Task {
                        // Asking once now also brings up the system permission for Face ID.
                        let ok = await VaultPasscode.authenticateWithBiometrics(reason: String(localized: "Your vault will open with \(lock.biometry.title)"))
                        finish(biometrics: ok)
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle())
                Button("Passcode Only") { finish(biometrics: false) }
                    .buttonStyle(.dsSecondary)
            }
        }
    }

    private func finish(biometrics: Bool) {
        lock.setUp(code: firstCode, biometrics: biometrics)
        DSHaptics.shared.play(.save)
        onFinish(true)
    }
}

#Preview {
    VaultSetupView { _ in }
}
