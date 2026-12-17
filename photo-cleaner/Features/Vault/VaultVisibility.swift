import SwiftUI

// MARK: - Code check

/// «Введите код» on a closed vault: wrong guesses count toward the usual pause,
/// Face ID stands in for the code when it's on. Calls `onVerified` once it's the owner.
struct VaultCodeCheck: View {
    let title: String
    var prompt = "Введите код"
    /// What the Face ID prompt says it's for.
    let reason: String
    /// The lock screen opens the vault with the code; everyone else only checks it.
    var opensVault = false
    /// Face ID right away — the keypad is only the fallback.
    var asksBiometricsFirst = true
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
                biometry: lock.canUseBiometrics ? lock.biometry : .none,
                onBiometry: { Task { await tryBiometrics() } },
                isPaused: paused,
                onComplete: check
            )
        }
        .task {
            guard asksBiometricsFirst else { return }
            // Lets the screen settle first, so the prompt doesn't land mid-animation.
            try? await Task.sleep(for: .milliseconds(450))
            await tryBiometrics()
        }
    }

    private func pauseText(now: Date) -> String {
        guard let pausedUntil else { return "" }
        let seconds = max(0, Int(pausedUntil.timeIntervalSince(now).rounded(.up)))
        return seconds >= 60 ? "Слишком много попыток. Ещё \(seconds / 60) мин" : "Слишком много попыток. Ещё \(seconds) с"
    }

    private func check(_ code: String) -> VaultCodeFeedback {
        switch opensVault ? lock.unlock(code: code) : lock.verify(code: code) {
        case .unlocked:
            onVerified()
            return .accept
        case .wrong(let left):
            isError = true
            message = left > 0 && left <= 3
                ? "Неверный код. \(left == 1 ? "Осталась 1 попытка" : "Осталось \(left) попытки")"
                : "Неверный код"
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

/// The glass ✕ in a code sheet's top-leading corner.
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
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .accessibilityLabel("Закрыть")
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
                title: "Вернуть сейф",
                prompt: "Введите код — и сейф снова появится на главном",
                reason: "Сейф снова появится на главном экране",
                onVerified: finish
            )

            Spacer(minLength: 0)

            Button("Забыли код?") {
                Task {
                    guard await lock.verifyOwner(reason: "Подтвердите, что это вы, чтобы вернуть сейф на главный экран") else { return }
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
        .background(DSAuroraBackground())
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
                Text("Скрыть сейф?")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Карточка уйдёт с главного экрана, а кнопка «Спрятать» — с фото. Всё, что внутри, останется под замком.")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VaultReturnGuide(needsCode: lock.isSetUp)

            VStack(spacing: DS.Spacing.s) {
                Button("Скрыть") {
                    dismiss()
                    onConfirm()
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: .vault))
                Button("Отмена") { dismiss() }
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
        .presentationBackground(DS.Palette.surface)
    }

    /// The vault's padlock with a small «eye crossed out» seal on its corner.
    private var emblem: some View {
        VaultEmblem(size: 72)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DS.Swatch.vault.gradient)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(DS.Palette.background))
                    .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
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
                Text("Как вернуть — в настройках")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }

            HStack(spacing: DS.Spacing.s) {
                DSGlyphBadge(glyph: .lock, swatch: .vault, size: 32)
                Text("Сейф на главном")
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                Spacer(minLength: DS.Spacing.xs)
                DSToggle(isOn: $isOn, swatch: .vault)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .fill(DS.Palette.background)
            )

            if needsCode {
                HStack(spacing: 6) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DS.Swatch.vault.gradient)
                    Text("Включите и введите код сейфа")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(DS.Palette.surfaceMuted)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(needsCode
            ? "Как вернуть: Настройки, «Сейф на главном» — включите и введите код сейфа"
            : "Как вернуть: Настройки, «Сейф на главном» — включите")
        .task {
            // One demonstration flick once the sheet has risen, then it rests «on».
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(.spring(response: 0.34, dampingFraction: 0.68)) { isOn = true }
        }
    }
}

// MARK: - Transition

extension AnyTransition {
    /// The vault tile folding out of sight: shrinks, blurs and fades — and back the same way.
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
            .blur(radius: 10 * progress)
            .opacity(1 - progress)
    }
}

#Preview("Hide") {
    Color.clear.sheet(isPresented: .constant(true)) { VaultHideSheet {} }
}

#Preview("Bring back") {
    VaultRevealSheet {}
}
