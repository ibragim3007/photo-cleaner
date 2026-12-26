import SwiftUI

/// What the swipes add up to: total space freed, its share of the library,
/// and the two queues — delete and compress — each with its own action.
/// Hosts put it in a scroll view; it pushes the compress flow by itself.
struct VideoSwipeSummary: View {
    @Bindable var viewModel: VideoSwipeViewModel

    @State private var compressModel: VideoCompressViewModel?
    @State private var showsCompress = false
    @State private var paywall: PaywallSource?

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            hero
                .dsAppear(index: 0)

            if viewModel.libraryBytes > 0 {
                FreedSpaceCard(
                    libraryBytes: viewModel.libraryBytes,
                    deleteBytes: viewModel.deleteBytes,
                    compressSavings: viewModel.compressSavings
                )
                .dsAppear(index: 1)
            }

            if !viewModel.deleteQueue.isEmpty {
                deleteSection
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                    .dsAppear(index: 2)
            }

            if !viewModel.compressQueue.isEmpty {
                compressSection
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                    .dsAppear(index: 3)
            }
        }
        .animation(DS.Motion.standard, value: viewModel.deleteQueue.map(\.id))
        .animation(DS.Motion.standard, value: viewModel.compressQueue.map(\.id))
        // «Удалить» without Premium sets `paywall`; without this cover the tap did nothing.
        .fullScreenCover(item: $paywall) { source in
            PaywallView(source: source, subject: PaywallSubject(videos: viewModel.deleteQueue))
        }
        .navigationDestination(isPresented: $showsCompress) {
            if let compressModel {
                CompressFlowScreen(viewModel: compressModel)
            }
        }
        .onChange(of: showsCompress) { _, isShown in
            // Left mid-run: it goes on behind the snackbar and comes back below once it ends.
            guard !isShown, let model = compressModel, !model.isBusy else { return }
            viewModel.absorb(model)
            compressModel = nil
        }
        // A run that went on behind the snackbar is over: take its outcome.
        .onChange(of: compressModel?.isBusy) { wasBusy, isBusy in
            guard wasBusy == true, isBusy == false, !showsCompress, let model = compressModel else { return }
            viewModel.absorb(model)
            compressModel = nil
        }
    }

    // MARK: Hero

    private var hero: some View {
        let hasCompression = viewModel.compressSavings > 0
        return HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("Will free up")
                    .dsFont(DS.Typography.overline)
                Text((hasCompression ? "≈ " : "") + DS.Format.bytes(viewModel.freedBytes))
                    .dsFont(DS.Typography.display)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.freedBytes)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(heroLine)
                    .dsFont(DS.Typography.caption)
                    .contentTransition(.numericText())
            }
            .foregroundStyle(AppMode.swipeVideos.swatch.onFill)
            Spacer(minLength: 0)
            ModeIllustration(mode: .swipeVideos, size: 100)
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.m)
        .dsTile(AppMode.swipeVideos.swatch, radius: DS.Radius.xl)
        .animation(.snappy, value: viewModel.freedBytes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Will free up \(DS.Format.bytes(viewModel.freedBytes)). \(heroLine)")
    }

    private var heroLine: String {
        var parts: [String] = []
        if !viewModel.deleteQueue.isEmpty { parts.append(String(localized: "delete \(viewModel.deleteQueue.count)")) }
        if !viewModel.compressQueue.isEmpty { parts.append(String(localized: "compress \(viewModel.compressQueue.count)")) }
        guard !parts.isEmpty else { return String(localized: "Nothing selected yet") }
        return String(localized: "Videos: \(parts.joined(separator: " · "))")
    }

    // MARK: Delete

    private var deleteSection: some View {
        VideoQueueSection(
            icon: .symbol("xmark"),
            swatch: .delete,
            title: String(localized: "Delete"),
            subtitle: String(localized: "\(viewModel.deleteQueue.count) videos"),
            amount: "−\(DS.Format.bytes(viewModel.deleteBytes))",
            videos: viewModel.deleteQueue,
            detail: { DS.Format.bytes($0.bytes) },
            onKeep: keep,
            note: String(localized: "Videos go to Recently Deleted. You can restore them within 30 days.")
        ) {
            Button {
                ProGate.run(.videoDelete, paywall: $paywall) {
                    Task { await viewModel.deleteQueued() }
                }
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    if viewModel.isDeleting {
                        ProgressView().tint(DS.Swatch.delete.onFill)
                    } else {
                        ProActionIcon()
                    }
                    Text("Delete \(viewModel.deleteQueue.count) videos")
                        .contentTransition(.numericText())
                }
            }
            .buttonStyle(.dsDestructive)
            .disabled(viewModel.isDeleting)
        }
    }

    // MARK: Compress

    private var compressSection: some View {
        let savings = viewModel.compressSavings
        return VideoQueueSection(
            icon: .glyph(.squeeze),
            swatch: .ocean,
            title: String(localized: "Compress"),
            subtitle: String(localized: "\(viewModel.compressQueue.count) videos · \(DS.Format.bytes(viewModel.compressBytes))"),
            amount: savings > 0 ? "≈ −\(DS.Format.bytes(savings))" : String(localized: "Already small"),
            videos: viewModel.compressQueue,
            detail: { video in
                let saved = viewModel.estimatedSavings(for: video)
                return saved > 0 ? "−\(DS.Format.bytes(saved))" : DS.Format.bytes(video.bytes)
            },
            onKeep: keep,
            note: String(localized: "You'll pick the quality in the next step. Space is freed once you delete the originals after compressing.")
        ) {
            Button {
                // Back to the run that's still going, or a new one.
                if compressModel?.isBusy != true {
                    compressModel = viewModel.makeCompressModel()
                }
                showsCompress = true
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: DS.Palette.onAccent)
                    Text("Compress \(viewModel.compressQueue.count) videos")
                        .contentTransition(.numericText())
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
            .disabled(viewModel.isDeleting)
        }
    }

    private func keep(_ video: LibraryVideo) {
        DSHaptics.shared.play(.undo)
        withAnimation(DS.Motion.standard) { viewModel.keep(video) }
        viewModel.toast = DSToastMessage(symbol: "heart.fill", text: String(localized: "The video will stay"), swatch: .keep)
    }
}

// MARK: - Freed space

/// The library as one bar: what deleting frees, what compressing saves, and what stays.
struct FreedSpaceCard: View {
    let libraryBytes: Int64
    let deleteBytes: Int64
    let compressSavings: Int64

    private var freed: Int64 { deleteBytes + compressSavings }
    private var after: Int64 { max(0, libraryBytes - freed) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Videos in your library")
                    .dsFont(DS.Typography.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(DS.Palette.textPrimary)
                Spacer(minLength: DS.Spacing.xs)
                Text(DS.Format.bytes(libraryBytes))
                    .foregroundStyle(DS.Palette.textSecondary)
                + Text("  →  ")
                    .foregroundStyle(DS.Palette.textTertiary)
                + Text((compressSavings > 0 ? "≈ " : "") + DS.Format.bytes(after))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fontWeight(.bold)
            }
            .dsFont(DS.Typography.caption)
            .monospacedDigit()

            bar

            VStack(spacing: DS.Spacing.xs) {
                if deleteBytes > 0 {
                    legend(swatch: .delete, title: "Deleting", value: DS.Format.bytes(deleteBytes))
                }
                if compressSavings > 0 {
                    legend(swatch: .ocean, title: "To compress", value: "≈ " + DS.Format.bytes(compressSavings))
                }
            }
            .padding(.top, DS.Spacing.xxs)
        }
        .padding(DS.Spacing.l)
        .dsSurface()
        .animation(DS.Motion.standard, value: freed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Videos take up \(DS.Format.bytes(libraryBytes)), about \(DS.Format.bytes(after)) after cleanup")
    }

    private var bar: some View {
        GeometryReader { geo in
            let total = Double(max(libraryBytes, 1))
            let width = geo.size.width
            let deleteWidth = deleteBytes > 0 ? max(6, width * Double(deleteBytes) / total) : 0
            let compressWidth = compressSavings > 0 ? max(6, width * Double(compressSavings) / total) : 0

            HStack(spacing: 2) {
                if deleteWidth > 0 {
                    Capsule().fill(DS.Swatch.delete.fill).frame(width: deleteWidth)
                }
                if compressWidth > 0 {
                    Capsule().fill(DS.Swatch.ocean.fill).frame(width: compressWidth)
                }
                Capsule().fill(DS.Palette.surfaceMuted)
            }
        }
        .frame(height: 14)
    }

    private func legend(swatch: DS.Swatch, title: LocalizedStringKey, value: String) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Circle().fill(swatch.fill).frame(width: 10, height: 10)
            Text(title)
                .foregroundStyle(DS.Palette.textSecondary)
            Spacer(minLength: DS.Spacing.xs)
            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(DS.Palette.textPrimary)
        }
        .dsFont(DS.Typography.callout)
        .lineLimit(1)
    }
}

// MARK: - Queue section

/// Card for one queue: flat icon badge, title and amount, a strip of thumbnails
/// (each can be sent back), a short note and the section's action.
struct VideoQueueSection<Action: View>: View {
    let icon: DSGlossyBadge.Icon
    let swatch: DS.Swatch
    let title: String
    let subtitle: String
    let amount: String
    let videos: [LibraryVideo]
    let detail: (LibraryVideo) -> String
    let onKeep: (LibraryVideo) -> Void
    let note: String
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            HStack(spacing: DS.Spacing.s) {
                badge
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(subtitle)
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                Spacer(minLength: DS.Spacing.xs)
                Text(amount)
                    .dsFont(DS.Typography.title)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(swatch.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .combine)

            ScrollView(.horizontal) {
                LazyHStack(spacing: DS.Spacing.xs) {
                    ForEach(videos) { video in
                        QueueThumbnail(video: video, detail: detail(video), swatch: swatch) {
                            onKeep(video)
                        }
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, DS.Spacing.m)
                .padding(.vertical, DS.Spacing.xxs)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -DS.Spacing.m)
            .frame(height: 124)

            HStack(alignment: .top, spacing: DS.Spacing.xs) {
                DSGlyphView(glyph: .shield, size: 16, color: DS.Swatch.keep.ink)
                Text(note)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            action()
        }
        .padding(DS.Spacing.m)
        .dsSurface()
    }

    /// Swatch-ink icon on its soft ground — the flat twin of `DSIconBadge`.
    private var badge: some View {
        Group {
            switch icon {
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(swatch.ink)
            case .glyph(let glyph):
                DSGlyphView(glyph: glyph, size: 20, weight: 0.1, color: swatch.ink)
            }
        }
        .frame(width: 40, height: 40)
        .background(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).fill(swatch.soft))
        .accessibilityHidden(true)
    }
}

/// Small 3:4 thumbnail with duration, the section's number and a "keep" button.
private struct QueueThumbnail: View {
    let video: LibraryVideo
    let detail: String
    let swatch: DS.Swatch
    let onKeep: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)

        VideoThumbnail(asset: video.asset, pixelSide: 300)
            .frame(width: 87, height: 116)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(DS.Format.duration(video.duration))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                    Text(detail)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(DS.Palette.textOnColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Flat band keeps the numbers readable over any frame.
                .background(DS.Palette.scrim)
            }
            .clipShape(shape)
            .overlay(alignment: .topTrailing) {
                Button(action: onKeep) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(DS.Palette.scrim))
                        .padding(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.85))
                .accessibilityLabel("Keep Video")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Video \(DS.Format.duration(video.duration)), \(DS.Format.bytes(video.bytes))")
    }
}
