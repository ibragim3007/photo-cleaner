import SwiftUI

/// «Сейф»: a full-screen room over the app. Set up → code / Face ID → the gallery.
/// Closing it, or leaving the app, locks it again.
struct VaultScreen: View {
    @State private var lock = VaultLock.shared
    @State private var library = VaultLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if !lock.isSetUp {
                VaultSetupView { completed in
                    if !completed { dismiss() }
                }
                .transition(.opacity)
            } else if lock.isUnlocked {
                VaultGalleryView(onClose: close)
                    .transition(.opacity.combined(with: .scale(scale: 1.03)))
            } else {
                VaultLockView(onClose: { dismiss() })
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(.smooth(duration: 0.35), value: lock.isUnlocked)
        .animation(.smooth(duration: 0.35), value: lock.isSetUp)
        // The app switcher's snapshot never shows what's inside.
        .overlay {
            if scenePhase != .active && lock.isUnlocked {
                VaultPrivacyShield().transition(.opacity)
            }
        }
        .dsToast($library.toast)
        .onAppear { lock.refresh() }
    }

    private func close() {
        DSHaptics.shared.play(.tap)
        lock.lock()
        library.didLock()
        dismiss()
    }
}

/// Covers the screen while the app is in the background.
struct VaultPrivacyShield: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            VaultEmblem(size: 72)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Lock

/// Code or Face ID. Face ID is offered by itself as soon as the screen opens.
struct VaultLockView: View {
    let onClose: () -> Void

    @State private var lock = VaultLock.shared
    @State private var message: String?
    @State private var isError = false
    @State private var pausedUntil = VaultPasscode.pausedUntil
    @State private var resettingCode = false
    @State private var isOpening = false

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
                .accessibilityLabel("Закрыть")
                Spacer()
            }

            Spacer(minLength: 0)

            VaultEmblem(size: 76, isOpen: isOpening)

            if resettingCode {
                VaultCodeEntry(title: "Новый код", message: "Старый код больше не подойдёт") { code in
                    lock.changeCode(to: code)
                    resettingCode = false
                    _ = lock.unlock(code: code)
                    return .accept
                }
                .transition(.opacity)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let paused = pausedUntil.map { $0 > context.date } ?? false
                    VaultCodeEntry(
                        title: "Сейф",
                        message: paused ? pauseText(now: context.date) : message ?? "Введите код",
                        messageIsError: paused || isError,
                        biometry: lock.canUseBiometrics ? lock.biometry : .none,
                        onBiometry: { Task { await tryBiometrics() } },
                        isPaused: paused,
                        onComplete: check
                    )
                }
            }

            Spacer(minLength: 0)

            if !resettingCode {
                Button("Забыли код?") {
                    Task {
                        guard await lock.verifyOwnerForReset() else { return }
                        withAnimation(DS.Motion.standard) { resettingCode = true }
                    }
                }
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.m)
        .background(DSAuroraBackground())
        .task {
            // Face ID right away — the keypad is only the fallback.
            try? await Task.sleep(for: .milliseconds(350))
            await tryBiometrics()
        }
    }

    private func pauseText(now: Date) -> String {
        guard let pausedUntil else { return "" }
        let seconds = max(0, Int(pausedUntil.timeIntervalSince(now).rounded(.up)))
        return seconds >= 60 ? "Слишком много попыток. Ещё \(seconds / 60) мин" : "Слишком много попыток. Ещё \(seconds) с"
    }

    private func check(_ code: String) -> VaultCodeFeedback {
        switch lock.unlock(code: code) {
        case .unlocked:
            isOpening = true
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
        guard lock.canUseBiometrics, VaultPasscode.pausedUntil == nil else { return }
        if await lock.unlockWithBiometrics() {
            DSHaptics.shared.play(.keep)
        }
    }
}
