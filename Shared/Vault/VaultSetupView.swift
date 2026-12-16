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
        .background(DSAuroraBackground())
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
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .accessibilityLabel(step == .intro ? "Закрыть" : "Назад")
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
                Text("Сейф")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(context ?? "Личные фото и видео — под кодом")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .dsAppear(index: 1)

            VStack(alignment: .leading, spacing: DS.Spacing.l) {
                point(.lock, "Шифруется на этом iPhone", "Открыть сейф можно только по коду или Face ID")
                point(.trash, "Исчезает из галереи", "Оригинал iOS ещё 30 дней хранит в «Недавно удалённых»")
                point(.restore, "Возвращается в один тап", "Любое фото можно вернуть в галерею")
            }
            .padding(DS.Spacing.l)
            .dsSurface()
            .dsAppear(index: 2)

            Spacer()

            Button("Придумать код") {
                DSHaptics.shared.play(.tap)
                step = .create
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: .vault))
            .dsAppear(index: 3)
        }
    }

    private func point(_ glyph: DSGlyph, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphBadge(glyph: glyph, swatch: .vault, size: 40)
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
                title: step == .create ? "Придумайте код" : "Повторите код",
                message: mismatch ? "Коды не совпали — попробуйте ещё раз" : step == .create ? "4 цифры, чтобы открывать сейф" : "Чтобы не ошибиться",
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
                .foregroundStyle(.white)
                .frame(width: 104, height: 104)
                .dsGlossy(.vault, radius: 32)
            VStack(spacing: DS.Spacing.xs) {
                Text("Открывать по \(lock.biometry.title)?")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Быстрее, чем код. Код всё равно останется на всякий случай")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            Spacer()
            VStack(spacing: DS.Spacing.s) {
                Button("Включить \(lock.biometry.title)") {
                    Task {
                        // Asking once now also brings up the system permission for Face ID.
                        let ok = await VaultPasscode.authenticateWithBiometrics(reason: "Сейф будет открываться по \(lock.biometry.title)")
                        finish(biometrics: ok)
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: .vault))
                Button("Только код") { finish(biometrics: false) }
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
