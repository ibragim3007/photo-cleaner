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
                VaultSetupView(context: setupContext) { completed in
                    if completed { Task { await hide() } } else { step = .choose }
                }
            case .hiding: working(title: "Hiding in your vault", detail: "Encrypting on this iPhone", swatch: .vault)
            case .hidden(let outcome): hiddenView(outcome)
            case .compressSetup: compressSetup
            case .compressing: working(title: "Compressing", detail: "\(Int(progress * 100))%", swatch: .grape)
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

    /// "3 photos", "1 video", "2 photos and 1 video".
    private var countText: String {
        let photos = String(localized: "\(photoCount) photos")
        let videos = String(localized: "\(videoCount) videos")
        if videoCount == 0 { return photos }
        if photoCount == 0 { return videos }
        return String(localized: "\(photos) and \(videos)", comment: "Shared items: \"2 photos and 1 video\"")
    }

    private var setupContext: String {
        let one = media.count == 1
        if videoCount == 0 {
            return one ? String(localized: "Create a passcode, and the photo goes into your vault") : String(localized: "Create a passcode, and the photos go into your vault")
        }
        if photoCount == 0 {
            return one ? String(localized: "Create a passcode, and the video goes into your vault") : String(localized: "Create a passcode, and the videos go into your vault")
        }
        return String(localized: "Create a passcode, and the files go into your vault")
    }

    private var hiddenTitle: String {
        let one = media.count == 1
        if videoCount == 0 { return one ? String(localized: "Photo is in your vault") : String(localized: "Photos are in your vault") }
        if photoCount == 0 { return one ? String(localized: "Video is in your vault") : String(localized: "Videos are in your vault") }
        return String(localized: "Files are in your vault")
    }

    // MARK: Loading

    private func load() async {
        media = await SharedMediaLoader.load(providers)
        step = media.isEmpty ? .failed(String(localized: "Couldn't open these files")) : .choose
    }

    private var loading: some View {
        VStack(spacing: DS.Spacing.m) {
            ProgressView()
            Text("Opening…")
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
                    title: String(localized: "Hide in Vault"),
                    detail: String(localized: "Encrypted behind your passcode and removed from your library")
                ) {
                    step = VaultPasscode.isSet ? .hiding : .setup
                    if VaultPasscode.isSet { Task { await hide() } }
                }

                let saved = totalBytes - estimatedAfter(.gentle)
                choiceCard(
                    glyph: .squeeze,
                    swatch: .grape,
                    title: String(localized: "Compress"),
                    detail: saved > 0 ? String(localized: "Frees up ≈ \(DS.Format.bytes(saved)), looks just the same") : String(localized: "Smaller files with almost no loss in quality")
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
            .accessibilityLabel("Close")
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
            step = .failed(String(localized: "Couldn't hide them. Try again"))
            return
        }

        SharedActivity.recordHidden(items.count)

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
            ? String(localized: "Removed from your library. The original stays in Recently Deleted for 30 days, and you can clear it from there")
            : String(localized: "Removed from your library. The originals stay in Recently Deleted for 30 days, and you can clear them from there")
        case .partly: String(localized: "Some originals are still in your library. CleanMe will offer to remove them when you open the vault")
        case .declined: one
            ? String(localized: "The original is still in your library. Delete it yourself if you like")
            : String(localized: "The originals are still in your library. Delete them yourself if you like")
        case .notFound: one
            ? String(localized: "The original is still in your library. Open the vault in CleanMe to remove it in one tap")
            : String(localized: "The originals are still in your library. Open the vault in CleanMe to remove them in one tap")
        }
        return result(
            emblem: VaultEmblem(size: 96),
            title: hiddenTitle,
            detail: note
        ) {
            Button("Done", action: onDone)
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
                .accessibilityLabel("Back")
                Spacer()
            }
            .padding(.top, DS.Spacing.s)

            DSGlyphView(glyph: .squeeze, size: 44, weight: 0.11, color: DS.Swatch.grape.onFill)
                .frame(width: 88, height: 88)
                .dsTile(.grape, radius: DS.Radius.xl)

            VStack(spacing: DS.Spacing.xxs) {
                Text("Compress \(countText)")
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
                sizeColumn("Now", totalBytes, tint: DS.Palette.textPrimary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
                sizeColumn("After ≈", estimatedAfter(level), tint: DS.Palette.Tint.grape)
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
                    Text("Compress")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    private func sizeColumn(_ title: LocalizedStringKey, _ bytes: Int64, tint: Color) -> some View {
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
        if !done.isEmpty { SharedActivity.recordCompressedFromPhotos(done.count) }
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
                    title: String(localized: "Already light"),
                    detail: String(localized: "They can't get smaller without losing quality, so we left them as they are")
                ) {
                    Button("Done", action: onDone).buttonStyle(DSPrimaryButtonStyle())
                }
            } else {
                result(
                    emblem: DSGlyphView(glyph: .squeeze, size: 44, weight: 0.11, color: DS.Swatch.grape.onFill).frame(width: 96, height: 96).dsTile(.grape, radius: DS.Radius.xl),
                    title: "−\(DS.Format.bytes(before - after))",
                    detail: savedToLibrary
                        ? (results.count == 1
                            ? (canReplace ? String(localized: "The compressed version replaced the original in your library") : String(localized: "The compressed copy was saved to your library"))
                            : (canReplace ? String(localized: "The compressed versions replaced the originals in your library") : String(localized: "The compressed copies were saved to your library")))
                        : results.count < media.count
                            ? String(localized: "\(DS.Format.bytes(before)) → \(DS.Format.bytes(after)). The rest are already light")
                            : "\(DS.Format.bytes(before)) → \(DS.Format.bytes(after))"
                ) {
                    if savedToLibrary {
                        Button("Done", action: onDone).buttonStyle(DSPrimaryButtonStyle())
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
                            Text(canReplace ? "Replace in Library" : "Save to Library")
                        }
                        .buttonStyle(DSPrimaryButtonStyle())

                        Button {
                            shareURLs = results.map(\.1.url)
                        } label: {
                            Label(results.count == 1 ? "Send Compressed File" : "Send Compressed Files", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.dsSecondary)
                    }
                }
            }
        }
    }

    // MARK: Shared pieces

    private func working(title: LocalizedStringKey, detail: LocalizedStringKey, swatch: DS.Swatch) -> some View {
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
                Text(step == .hiding ? detail : "Don't close this window")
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
        DSEmptyState(systemName: "exclamationmark.triangle", tint: DS.Palette.Tint.delete, title: String(localized: "Something went wrong"), message: message) {
            Button("Close", action: onDone).buttonStyle(.dsSecondary)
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
