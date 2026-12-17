import PhotosUI
import SwiftUI
import UIKit

// MARK: - Albums

/// Vault albums with a tick where the chosen photos already are. Tap to add or take out.
struct VaultAlbumSheet: View {
    let items: [VaultItem]
    let onNewAlbum: () -> Void

    @State private var library = VaultLibrary.shared
    @Environment(\.dismiss) private var dismiss

    /// Re-read from the library so ticks update as albums change.
    private var current: [VaultItem] {
        let ids = Set(items.map(\.id))
        return library.items.filter { ids.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DS.Spacing.xs) {
                    Button(action: onNewAlbum) {
                        row(title: "Новый альбом", subtitle: nil, isOn: nil) {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(DS.Palette.Tint.vault)
                        }
                    }
                    .buttonStyle(DSPressableButtonStyle())

                    ForEach(library.albums) { album in
                        let count = library.items.filter { $0.albumIDs.contains(album.id) }.count
                        Button {
                            library.toggle(current, in: album)
                        } label: {
                            row(title: album.title, subtitle: "\(count) \(DS.Format.plural(count, "файл", "файла", "файлов"))", isOn: library.isEvery(current, in: album)) {
                                Image(systemName: "rectangle.stack.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(DS.Palette.Tint.vault)
                            }
                        }
                        .buttonStyle(DSPressableButtonStyle())
                    }
                }
                .padding(DS.Spacing.screen)
            }
            .background(DS.Palette.background)
            .navigationTitle("В альбом")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    private func row(title: String, subtitle: String?, isOn: Bool?, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: DS.Spacing.s) {
            icon()
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).fill(DS.Palette.Tint.vault.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            Spacer()
            if let isOn {
                DSSelectionCheck(isOn: isOn, swatch: .vault, size: 26)
            }
        }
        .padding(DS.Spacing.s)
        .dsSurface(radius: DS.Radius.l)
        .contentShape(.rect)
    }
}

// MARK: - Compress

/// Two levels, the expected result, one button. Re-encodes inside the vault.
struct VaultCompressSheet: View {
    let items: [VaultItem]
    let onDone: () -> Void

    @State private var library = VaultLibrary.shared
    @State private var level: MediaShrinker.Level = .gentle
    @State private var isRunning = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let estimate = library.estimate(items, level: level)
        VStack(spacing: DS.Spacing.l) {
            Capsule().fill(DS.Palette.hairline).frame(width: 36, height: 5).padding(.top, DS.Spacing.xs)

            if let progress = library.compressProgress {
                Spacer()
                DSProgressRing(progress: progress.fraction, swatch: .grape, lineWidth: 12) {
                    Text("\(progress.done)/\(progress.total)")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                }
                .frame(width: 140, height: 140)
                Text("Сжимаем внутри сейфа")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                Spacer()
            } else {
                VStack(spacing: DS.Spacing.xxs) {
                    Text("Сжать \(items.count) \(DS.Format.plural(items.count, "файл", "файла", "файлов"))")
                        .dsFont(DS.Typography.title)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("Копия в сейфе станет легче, качество — на выбор")
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .multilineTextAlignment(.center)

                DSSegmentedPicker(selection: $level, options: MediaShrinker.Level.allCases, swatch: .grape) { option, _ in
                    Text(option.title).dsFont(DS.Typography.button)
                }

                HStack(spacing: DS.Spacing.m) {
                    sizeColumn("Сейчас", DS.Format.bytes(estimate.before), tint: DS.Palette.textPrimary)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(DS.Palette.textTertiary)
                    sizeColumn("Будет ≈", DS.Format.bytes(estimate.after), tint: DS.Palette.Tint.grape)
                }
                .padding(DS.Spacing.m)
                .frame(maxWidth: .infinity)
                .dsSurface()

                Text(level.detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.opacity)

                Spacer(minLength: 0)

                Button {
                    isRunning = true
                    Task {
                        await library.compress(items, level: level)
                        onDone()
                        dismiss()
                    }
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: .white)
                        Text("Сжать")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle())
                .disabled(isRunning)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.m)
        .animation(DS.Motion.standard, value: library.compressProgress == nil)
        .interactiveDismissDisabled(isRunning)
    }

    private func sizeColumn(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
            Text(value)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Change code

/// Current code (or Face ID) → new code → once more. From the vault's menu or, closed,
/// from the home card's long-press menu — so the first step counts wrong guesses like the lock screen.
struct VaultChangeCodeSheet: View {
    private enum Step: Int { case current, new, again }

    @State private var step = Step.current
    @State private var firstCode = ""
    @State private var mismatch = false
    @State private var isDone = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            VaultSheetCloseButton { dismiss() }
                .opacity(isDone ? 0 : 1)

            Spacer(minLength: 0)

            VStack(spacing: DS.Spacing.s) {
                VaultEmblem(size: 64, isOpen: step != .current)
                DSPageDots(count: 3, index: step.rawValue, tint: DS.Palette.Tint.vault)
                    .accessibilityHidden(false)
                    .accessibilityLabel("Шаг \(step.rawValue + 1) из 3")
            }

            ZStack {
                switch step {
                case .current:
                    VaultCodeCheck(
                        title: "Текущий код",
                        prompt: "Сначала введите код, который сейчас",
                        reason: "Подтвердите, что это вы, чтобы сменить код сейфа",
                        onVerified: { advance(to: .new, after: 360) }
                    )
                    .transition(stepTransition)
                case .new, .again:
                    VaultCodeEntry(
                        title: step == .new ? "Новый код" : "Повторите новый код",
                        message: mismatch
                            ? "Коды не совпали — придумайте ещё раз"
                            : step == .new ? "4 цифры — старый перестанет подходить" : "Чтобы не ошибиться",
                        messageIsError: mismatch,
                        onComplete: entered
                    )
                    .id(step)
                    .transition(stepTransition)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.m)
        .padding(.bottom, DS.Spacing.m)
        .background(DSAuroraBackground())
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: step)
        .animation(DS.Motion.standard, value: isDone)
    }

    private var stepTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private func advance(to next: Step, after milliseconds: Int) {
        Task {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            step = next
        }
    }

    private func entered(_ code: String) -> VaultCodeFeedback {
        switch step {
        case .current:
            return .reject
        case .new:
            firstCode = code
            mismatch = false
            step = .again
            return .next
        case .again:
            guard code == firstCode else {
                mismatch = true
                advance(to: .new, after: 450)
                return .reject
            }
            isDone = true
            VaultLock.shared.changeCode(to: code)
            VaultLibrary.shared.toast = DSToastMessage(symbol: "key.fill", text: "Код сейфа изменён", swatch: .vault)
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                dismiss()
            }
            return .accept
        }
    }
}

// MARK: - System pickers

/// The system photo picker over the whole library — returns asset IDs, so originals can be removed.
struct VaultPhotoPicker: UIViewControllerRepresentable {
    let onPick: ([String]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.selectionLimit = 0
        configuration.filter = .any(of: [.images, .videos, .livePhotos])
        configuration.preferredAssetRepresentationMode = .current
        configuration.selection = .ordered
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: ([String]) -> Void
        init(onPick: @escaping ([String]) -> Void) { self.onPick = onPick }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            onPick(results.compactMap(\.assetIdentifier))
        }
    }
}

/// Share sheet for decrypted copies; they're deleted once it closes.
struct VaultShareSheet: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            urls.forEach { try? FileManager.default.removeItem(at: $0) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
