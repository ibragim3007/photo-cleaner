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

/// Covers the screen while the app is in the background: an opaque ground, so nothing
/// of the gallery shows through in the app switcher.
struct VaultPrivacyShield: View {
    var body: some View {
        ZStack {
            Rectangle().fill(DS.Palette.background)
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
                        .background(Circle().fill(DS.Palette.surfaceMuted))
                        .contentShape(.circle)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
                .accessibilityLabel("Close")
                Spacer()
            }

            Spacer(minLength: 0)

            VaultEmblem(size: 76, isOpen: isOpening)

            if resettingCode {
                VaultCodeEntry(title: String(localized: "New passcode"), message: String(localized: "Your old passcode will stop working")) { code in
                    lock.changeCode(to: code)
                    resettingCode = false
                    _ = lock.unlock(code: code)
                    return .accept
                }
                .transition(.opacity)
            } else {
                VaultCodeCheck(title: String(localized: "Vault"), reason: String(localized: "Open your vault"), opensVault: true) {
                    isOpening = true
                }
            }

            Spacer(minLength: 0)

            if !resettingCode {
                Button("Forgot Passcode?") {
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
        .dsScreenBackground()
    }
}
