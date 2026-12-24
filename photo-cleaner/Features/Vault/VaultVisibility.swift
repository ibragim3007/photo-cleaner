import SwiftUI

// MARK: - Code check

/// «Введите код» on a closed vault: wrong guesses count toward the usual pause,
/// Face ID stands in for the code when it's on. Calls `onVerified` once it's the owner.
struct VaultCodeCheck: View {
    let title: String
    var prompt = String(localized: "Enter passcode")
    /// What the Face ID prompt says it's for.
    let reason: String
    /// The lock screen opens the vault with the code; everyone else only checks it.
    var opensVault = false
    /// Face ID right away — the keypad is only the fallback.
    var asksBiometricsFirst = true
    /// Off where only the code will do: erasing the vault isn't a glance away.
    var allowsBiometrics = true
    let onVerified: () -> Void

    @State private var lock = VaultLock.shared
    @State private var message: String?
    @State private var isError = false
    @State private var pausedUntil = VaultPasscode.pausedUntil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let paused = pausedUntil.map { $0 > context.date } ?? false
            VaultCodeEntry(
                title: title,
                message: paused ? pauseText(now: context.date) : message ?? prompt,
                messageIsError: paused || isError,
                biometry: allowsBiometrics && lock.canUseBiometrics ? lock.biometry : .none,
                onBiometry: { Task { await tryBiometrics() } },
                isPaused: paused,
                onComplete: check
            )
        }
        .task {
            guard allowsBiometrics, asksBiometricsFirst else { return }
            // Lets the screen settle first, so the prompt doesn't land mid-animation.
            try? await Task.sleep(for: .milliseconds(450))
            await tryBiometrics()
        }
    }

    private func pauseText(now: Date) -> String {
        guard let pausedUntil else { return "" }
        let seconds = max(0, Int(pausedUntil.timeIntervalSince(now).rounded(.up)))
        return seconds >= 60 ? String(localized: "Too many attempts. Try again in \(seconds / 60) min") : String(localized: "Too many attempts. Try again in \(seconds) sec")
    }

    private func check(_ code: String) -> VaultCodeFeedback {
        switch opensVault ? lock.unlock(code: code) : lock.verify(code: code) {
        case .unlocked:
            onVerified()
            return .accept
        case .wrong(let left):
            isError = true
            message = left > 0 && left <= 3
                ? String(localized: "Wrong passcode. \(left) attempts left")
                : String(localized: "Wrong passcode")
            return .reject
        case .paused(let until):
            pausedUntil = until
            isError = true
            return .reject
        }
    }

    private func tryBiometrics() async {
        let passed = opensVault
            ? await lock.unlockWithBiometrics(reason: reason)
            : await lock.verifyWithBiometrics(reason: reason)
        guard passed else { return }
        DSHaptics.shared.play(.keep)
        onVerified()
    }
}

// MARK: - Sheet chrome

/// The flat round ✕ in a code sheet's top-leading corner.
struct VaultSheetCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            DSHaptics.shared.play(.tap)
            action()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: 40, height: 40)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .accessibilityLabel("Close")
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Bring back

/// Settings → «Сейф на главном»: the code (or Face ID) before the vault shows up again.
struct VaultRevealSheet: View {
    let onRevealed: () -> Void

    @State private var lock = VaultLock.shared
    @State private var isOpen = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            VaultSheetCloseButton { dismiss() }
                .opacity(isOpen ? 0 : 1)

            Spacer(minLength: 0)

            VaultEmblem(size: 64, isOpen: isOpen)

            VaultCodeCheck(
                title: String(localized: "Bring Back Vault"),
                prompt: String(localized: "Enter your passcode and the vault is back on the Home screen"),
                reason: String(localized: "The vault will be back on the Home screen"),
                onVerified: finish
            )

            Spacer(minLength: 0)

            Button("Forgot Passcode?") {
                Task {
                    guard await lock.verifyOwner(reason: String(localized: "Confirm it's you to bring the vault back to the Home screen")) else { return }
                    finish()
                }
            }
            .dsFont(DS.Typography.caption)
            .foregroundStyle(DS.Palette.textSecondary)
            .opacity(isOpen ? 0 : 1)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.m)
        .padding(.bottom, DS.Spacing.m)
        .dsScreenBackground()
        .animation(DS.Motion.standard, value: isOpen)
        .interactiveDismissDisabled(isOpen)
    }

    private func finish() {
        guard !isOpen else { return }
        isOpen = true
        Task {
            // The dots go green and the shackle springs open before the sheet leaves.
            try? await Task.sleep(for: .milliseconds(520))
            onRevealed()
        }
    }
}

// MARK: - Hide

/// «Скрыть сейф?»: what disappears, that nothing inside is lost, and exactly how to get it back.
struct VaultHideSheet: View {
    let onConfirm: () -> Void

    @State private var lock = VaultLock.shared
    @State private var height: CGFloat = 560
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            emblem
                .padding(.top, DS.Spacing.xs)

            VStack(spacing: DS.Spacing.xs) {
                Text("Hide Vault?")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("The card leaves the Home screen and Hide in Vault leaves the photo menus. Everything inside stays locked.")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VaultReturnGuide(needsCode: lock.isSetUp)

            VStack(spacing: DS.Spacing.s) {
                Button("Hide") {
                    dismiss()
                    onConfirm()
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: .vault))
                Button("Cancel") { dismiss() }
                    .buttonStyle(.dsPlain)
            }
            .padding(.top, DS.Spacing.xs)
        }
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.top, DS.Spacing.xl)
        .padding(.bottom, DS.Spacing.m)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        // Solid, not glass: the home tiles bleeding through compete with the guide.
        .presentationBackground(DS.Palette.sheet)
    }

    /// The vault's padlock with a small «eye crossed out» seal on its corner.
    private var emblem: some View {
        VaultEmblem(size: 72)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DS.Swatch.vault.ink)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(DS.Palette.surface))
                    .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
                    .offset(x: 8, y: 8)
            }
            .accessibilityHidden(true)
    }
}

/// A small copy of the settings row, with its switch flipping on by itself:
/// shows where the way back is, rather than describing it.
struct VaultReturnGuide: View {
    var needsCode = true

    @State private var isOn = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(spacing: 6) {
                DSGlyphView(glyph: .gear, size: 13, weight: 0.09, color: DS.Palette.textSecondary)
                    .frame(width: 13, height: 13)
                Text("How to bring it back: Settings")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }

            HStack(spacing: DS.Spacing.s) {
                VaultGlyphBadge(glyph: .lock, size: 32)
                Text("Vault on Home Screen")
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                Spacer(minLength: DS.Spacing.xs)
                DSToggle(isOn: $isOn, swatch: .vault)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .dsSurface(radius: DS.Radius.m)

            if needsCode {
                HStack(spacing: 6) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DS.Swatch.vault.ink)
                    Text("Turn it on and enter your vault passcode")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(DS.Palette.background)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(needsCode
            ? Text("To bring it back: Settings, turn on Vault on Home Screen and enter your vault passcode")
            : Text("To bring it back: Settings, turn on Vault on Home Screen"))
        .task {
            // One demonstration flick once the sheet has risen, then it rests «on».
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(.spring(response: 0.34, dampingFraction: 0.68)) { isOn = true }
        }
    }
}

// MARK: - Transition

extension AnyTransition {
    /// The vault tile folding out of sight: shrinks and fades — and back the same way.
    static var vaultTuck: AnyTransition {
        .modifier(
            active: VaultTuckModifier(progress: 1),
            identity: VaultTuckModifier(progress: 0)
        )
    }
}

private struct VaultTuckModifier: ViewModifier {
    let progress: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 - 0.12 * progress, anchor: .top)
            .opacity(1 - progress)
    }
}

#Preview("Hide") {
    Color.clear.sheet(isPresented: .constant(true)) { VaultHideSheet {} }
}

#Preview("Bring back") {
    VaultRevealSheet {}
}
