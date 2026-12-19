import SwiftUI
import UIKit

/// The share sheet's two answers, each a single clear path:
///
/// - «Спрятать в сейф»: (code on first use) → encrypt → remove the originals from the library.
/// - «Сжать»: pick a level → compress → replace in the library, save copies or share.
struct ShareFlowView: View {
    let providers: [NSItemProvider]
    let onDone: () -> Void

    private enum Step: Equatable {
        case loading
        case choose
        case setup
        case hiding
        case hidden(ShareLibrary.RemovalOutcome)
        case compressSetup
        case compressing
        case compressed
        case failed(String)
    }

    @State private var step: Step = .loading
    @State private var media: [SharedMedia] = []
    @State private var level: MediaShrinker.Level = .gentle
    @State private var progress = 0.0
    @State private var results: [(SharedMedia, MediaShrinker.Result)] = []
    @State private var savedToLibrary = false
    @State private var shareURLs: [URL]?

    var body: some View {
        ZStack {
            switch step {
            case .loading: loading
            case .choose: choose
            case .setup:
                VaultSetupView(context: "Придумайте код — и \(nounPhrase) окажутся в сейфе") { completed in
                    if completed { Task { await hide() } } else { step = .choose }
                }
            case .hiding: working(title: "Прячем в сейф", detail: "Шифруем на этом iPhone", swatch: .vault)
            case .hidden(let outcome): hiddenView(outcome)
            case .compressSetup: compressSetup
            case .compressing: working(title: "Сжимаем", detail: "\(Int(progress * 100))%", swatch: .grape)
            case .compressed: compressedView
            case .failed(let message): failed(message)
            }
        }
        .transition(.opacity)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: step)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dsScreenBackground()
        .task { await load() }
        .sheet(isPresented: Binding(get: { shareURLs != nil }, set: { if !$0 { shareURLs = nil } })) {
            if let shareURLs { ActivitySheet(items: shareURLs).presentationDetents([.medium, .large]) }
        }
    }

    // MARK: Words

    private var photoCount: Int { media.filter { !$0.isVideo }.count }
    private var videoCount: Int { media.filter(\.isVideo).count }
    private var totalBytes: Int64 { media.reduce(0) { $0 + $1.bytes } }

    /// "3 фото", "1 видео", "2 фото и 1 видео".
    private var countText: String {
        var parts: [String] = []
        if photoCount > 0 { parts.append("\(photoCount) фото") }
        if videoCount > 0 { parts.append("\(videoCount) видео") }
        return parts.joined(separator: " и ")
    }

    /// For sentences: "фото", "видео", "файлы".
    private var nounPhrase: String {
        if videoCount == 0 { return "фото" }
        if photoCount == 0 { return "видео" }
        return "файлы"
    }

    // MARK: Loading

    private func load() async {
        media = await SharedMediaLoader.load(providers)
        step = media.isEmpty ? .failed("Не удалось открыть эти файлы") : .choose
    }

    private var loading: some View {
        VStack(spacing: DS.Spacing.m) {
            ProgressView()
            Text("Открываем…")
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }

    // MARK: Choose

    private var choose: some View {
        VStack(spacing: DS.Spacing.xl) {
            topBar

            ThumbnailFan(images: media.prefix(3).compactMap(\.thumbnail))
                .padding(.top, DS.Spacing.s)

            VStack(spacing: DS.Spacing.xxs) {
                Text(countText)
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(DS.Format.bytes(totalBytes))
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }

            VStack(spacing: DS.Spacing.s) {
                choiceCard(
                    glyph: .lock,
                    swatch: .vault,
                    title: "Спрятать в сейф",
                    detail: "Зашифруем под код и уберём из галереи"
                ) {
                    step = VaultPasscode.isSet ? .hiding : .setup
                    if VaultPasscode.isSet { Task { await hide() } }
                }

                let saved = totalBytes - estimatedAfter(.gentle)
                choiceCard(
                    glyph: .squeeze,
                    swatch: .grape,
                    title: "Сжать",
                    detail: saved > 0 ? "Освободит ≈ \(DS.Format.bytes(saved)) — качество на вид то же" : "Уменьшим размер почти без потери качества"
                ) {
                    step = .compressSetup
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    private var topBar: some View {
        HStack {
            Button(action: onDone) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(DS.Palette.surfaceMuted))
                    .contentShape(.circle)
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
            .accessibilityLabel("Закрыть")
            Spacer()
        }
        .padding(.top, DS.Spacing.s)
    }

    private func choiceCard(glyph: DSGlyph, swatch: DS.Swatch, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.shared.play(.tap)
            action()
        } label: {
            HStack(spacing: DS.Spacing.m) {
                DSGlyphView(glyph: glyph, size: 28, weight: 0.12, color: swatch.onFill)
                    .frame(width: 56, height: 56)
                    .dsTile(swatch, radius: DS.Radius.l)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .dsFont(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(detail)
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsSurface(radius: DS.Radius.xl)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
    }

    // MARK: Hide

    private func hide() async {
        step = .hiding
        let store = VaultStore.shared
        let items = media
        let added: Bool = await Task.detached(priority: .userInitiated) {
            for item in items {
                guard (try? store.add(item.draft)) != nil else { return false }
            }
            return true
        }.value
        guard added else {
            step = .failed("Не удалось спрятать — попробуйте ещё раз")
            return
        }

        // With library access the originals go right here (one system prompt);
        // without it, the app offers to remove them the next time the vault opens.
        let outcome = await ShareLibrary.removeOriginals(of: media)
        switch outcome {
        case .removed:
            break
        case .partly, .declined, .notFound:
            if outcome != .declined {
                for item in media {
                    store.addPendingRemoval(VaultPendingRemoval(
                        id: UUID(),
                        originalFilename: item.filename,
                        capturedAt: item.draft.capturedAt,
                        pixelWidth: item.draft.pixelWidth,
                        pixelHeight: item.draft.pixelHeight,
                        isVideo: item.isVideo,
                        addedAt: .now
                    ))
                }
            }
        }
        DSHaptics.shared.play(.save)
        step = .hidden(outcome)
    }

    private func hiddenView(_ outcome: ShareLibrary.RemovalOutcome) -> some View {
        let one = media.count == 1
        let note: String = switch outcome {
        case .removed: one
            ? "Из галереи убрано. Оригинал ещё 30 дней лежит в «Недавно удалённых» — его можно очистить"
            : "Из галереи убрано. Оригиналы ещё 30 дней лежат в «Недавно удалённых» — их можно очистить"
        case .partly: "Часть оригиналов ещё в галерее — CleanMe предложит убрать их, когда откроете сейф"
        case .declined: one
            ? "Оригинал остался в галерее — удалите его сами, если нужно"
            : "Оригиналы остались в галерее — удалите их сами, если нужно"
        case .notFound: one
            ? "Оригинал ещё в галерее — откройте сейф в CleanMe, и он уберёт его одним нажатием"
            : "Оригиналы ещё в галерее — откройте сейф в CleanMe, и он уберёт их одним нажатием"
        }
        return result(
            emblem: VaultEmblem(size: 96),
            title: "\(nounPhrase.capitalizedFirst) в сейфе",
            detail: note
        ) {
            Button("Готово", action: onDone)
                .buttonStyle(DSPrimaryButtonStyle())
        }
    }

    // MARK: Compress

    private func estimatedAfter(_ level: MediaShrinker.Level) -> Int64 {
        media.reduce(0) { sum, item in
            sum + Int64(Double(item.bytes) * level.ratio(isVideo: item.isVideo, uti: VaultMedia.uti(of: item.url)))
        }
    }

    private var compressSetup: some View {
        VStack(spacing: DS.Spacing.l) {
            HStack {
                Button { step = .choose } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(DS.Palette.surfaceMuted))
                        .contentShape(.circle)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
                .accessibilityLabel("Назад")
                Spacer()
            }
            .padding(.top, DS.Spacing.s)

            DSGlyphView(glyph: .squeeze, size: 44, weight: 0.11, color: DS.Swatch.grape.onFill)
                .frame(width: 88, height: 88)
                .dsTile(.grape, radius: DS.Radius.xl)

            VStack(spacing: DS.Spacing.xxs) {
                Text("Сжать \(countText)")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(level.detail)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.opacity)
            }
            .multilineTextAlignment(.center)

            DSSegmentedPicker(selection: $level, options: MediaShrinker.Level.allCases, swatch: .grape) { option, _ in
                Text(option.title).dsFont(DS.Typography.button)
            }

            HStack(spacing: DS.Spacing.m) {
                sizeColumn("Сейчас", totalBytes, tint: DS.Palette.textPrimary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
                sizeColumn("Будет ≈", estimatedAfter(level), tint: DS.Palette.Tint.grape)
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity)
            .dsSurface()

            Spacer(minLength: 0)

            Button {
                Task { await compress() }
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: DS.Palette.onAccent)
                    Text("Сжать")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    private func sizeColumn(_ title: String, _ bytes: Int64, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
            Text(DS.Format.bytes(bytes))
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .animation(.snappy, value: bytes)
        }
        .frame(maxWidth: .infinity)
    }

    private func compress() async {
        step = .compressing
        progress = 0
        let level = level
        let items = media
        let directory = VaultStore.scratchDirectory()
        var done: [(SharedMedia, MediaShrinker.Result)] = []
        for (index, item) in items.enumerated() {
            let base = Double(index) / Double(items.count)
            let share = 1 / Double(items.count)
            let result = try? await MediaShrinker.shrink(item.url, isVideo: item.isVideo, level: level, in: directory) { fraction in
                Task { @MainActor in progress = base + share * fraction }
            }
            if let result { done.append((item, result)) }
            progress = base + share
        }
        results = done
        DSHaptics.shared.play(done.isEmpty ? .tap : .save)
        step = .compressed
    }

    private var compressedView: some View {
        let before = results.reduce(Int64(0)) { $0 + $1.0.bytes }
        let after = results.reduce(Int64(0)) { $0 + $1.1.bytes }
        let canReplace = LibraryMatcher.canRead
        return Group {
            if results.isEmpty {
                result(
                    emblem: DSGlyphView(glyph: .sparkle, size: 44, weight: 0.11, color: DS.Swatch.grape.onFill).frame(width: 96, height: 96).dsTile(.grape, radius: DS.Radius.xl),
                    title: "Уже лёгкие",
                    detail: "Сжать сильнее без потери качества не выйдет — оставили как есть"
                ) {
                    Button("Готово", action: onDone).buttonStyle(DSPrimaryButtonStyle())
                }
            } else {
                result(
                    emblem: DSGlyphView(glyph: .squeeze, size: 44, weight: 0.11, color: DS.Swatch.grape.onFill).frame(width: 96, height: 96).dsTile(.grape, radius: DS.Radius.xl),
                    title: "−\(DS.Format.bytes(before - after))",
                    detail: savedToLibrary
                        ? (results.count == 1
                            ? (canReplace ? "Сжатая версия заняла место оригинала в галерее" : "Сжатая копия сохранена в галерею")
                            : (canReplace ? "Сжатые версии заняли место оригиналов в галерее" : "Сжатые копии сохранены в галерею"))
                        : "\(DS.Format.bytes(before)) → \(DS.Format.bytes(after))\(results.count < media.count ? ". Остальные уже лёгкие" : "")"
                ) {
                    if savedToLibrary {
                        Button("Готово", action: onDone).buttonStyle(DSPrimaryButtonStyle())
                    } else {
                        Button {
                            Task {
                                _ = await ShareLibrary.requestAccess()
                                if await ShareLibrary.save(results, replacing: LibraryMatcher.canRead) {
                                    DSHaptics.shared.play(.save)
                                    withAnimation(DS.Motion.standard) { savedToLibrary = true }
                                }
                            }
                        } label: {
                            Text(canReplace ? "Заменить в галерее" : "Сохранить в галерею")
                        }
                        .buttonStyle(DSPrimaryButtonStyle())

                        Button {
                            shareURLs = results.map(\.1.url)
                        } label: {
                            Label(results.count == 1 ? "Отправить сжатое" : "Отправить сжатые", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.dsSecondary)
                    }
                }
            }
        }
    }

    // MARK: Shared pieces

    private func working(title: String, detail: String, swatch: DS.Swatch) -> some View {
        VStack(spacing: DS.Spacing.l) {
            DSProgressRing(progress: step == .compressing ? progress : 0.92, swatch: swatch, lineWidth: 12) {
                if step == .hiding {
                    DSGlyphView(glyph: .lock, size: 40, weight: 0.12, color: DS.Palette.Tint.vault)
                        .phaseAnimator([false, true]) { view, phase in view.scaleEffect(phase ? 1.06 : 0.94) } animation: { _ in .easeInOut(duration: 0.7) }
                } else {
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                        .contentTransition(.numericText())
                }
            }
            .frame(width: 150, height: 150)
            VStack(spacing: DS.Spacing.xxs) {
                Text(title)
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(step == .hiding ? detail : "Не закрывайте это окно")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .animation(.smooth, value: progress)
    }

    private func result(emblem: some View, title: String, detail: String, @ViewBuilder actions: () -> some View) -> some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()
            emblem
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(DS.Swatch.keep.onFill)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(DS.Swatch.keep.fill))
                        // A ring of the screen's own ground cuts the check out of the emblem.
                        .overlay(Circle().strokeBorder(DS.Palette.background, lineWidth: 3))
                        .offset(x: 8, y: 8)
                }
                .dsAppear(index: 0)
            VStack(spacing: DS.Spacing.xs) {
                Text(title)
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.opacity)
            }
            .multilineTextAlignment(.center)
            .dsAppear(index: 1)
            Spacer()
            VStack(spacing: DS.Spacing.s) { actions() }
                .dsAppear(index: 2)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    private func failed(_ message: String) -> some View {
        DSEmptyState(systemName: "exclamationmark.triangle", tint: DS.Palette.Tint.delete, title: "Не вышло", message: message) {
            Button("Закрыть", action: onDone).buttonStyle(.dsSecondary)
        }
    }
}

// MARK: - Pieces

/// Up to three shared photos fanned like a small pile.
private struct ThumbnailFan: View {
    let images: [UIImage]

    var body: some View {
        ZStack {
            ForEach(Array(images.enumerated()).reversed(), id: \.offset) { index, image in
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 110, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
                    // Flat border in the card color keeps the stacked photos apart without a shadow.
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous).strokeBorder(DS.Palette.surface, lineWidth: 3))
                    .rotationEffect(.degrees(Double(index) * (index.isMultiple(of: 2) ? 8 : -8)))
                    .offset(x: CGFloat(index) * (index.isMultiple(of: 2) ? 22 : -22), y: CGFloat(index) * 4)
            }
        }
        .frame(height: 160)
        .accessibilityHidden(true)
    }
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension String {
    /// "фото" → "Фото".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
