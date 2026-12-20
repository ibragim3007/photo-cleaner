import SwiftUI

/// «Отмеченные» for «Свайп видео», the twin of the photo `DeletionQueueView`:
/// «Удалить» and «Сжать» tabs, each with its grid and its own big action.
///
///  [ Удалить · 4 | Сжать · 2 ]     ← tabs only when both queues have videos
///  ┌───┐┌───┐┌───┐
///  └───┘└───┘└───┘
///  [  Удалить 4 видео · 2,1 ГБ  ]  ← red; on «Сжать» a violet «Сжать 2 видео»
struct VideoMarkedScreen: View {
    @Bindable var viewModel: VideoSwipeViewModel

    enum Tab: Hashable { case delete, compress }

    @State private var tab: Tab
    /// What the last delete removed — shown instead of «Пусто», with where the videos went.
    @State private var cleaned: (count: Int, bytes: Int64)?
    @State private var paywall: PaywallSource?
    @State private var compressModel: VideoCompressViewModel?
    @State private var showsCompress = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    init(viewModel: VideoSwipeViewModel) {
        self.viewModel = viewModel
        // Only compression waiting: open straight on it.
        let compressOnly = viewModel.deleteQueue.isEmpty && !viewModel.compressQueue.isEmpty
        _tab = State(initialValue: compressOnly ? .compress : .delete)
    }

    private var hasTabs: Bool { !viewModel.compressQueue.isEmpty }
    /// The compress tab goes away once its queue is done; the screen falls back to deletion.
    private var activeTab: Tab { hasTabs ? tab : .delete }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.s) {
                if activeTab == .compress { compressNote }
                LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                    switch activeTab {
                    case .delete:
                        ForEach(viewModel.deleteQueue) { video in
                            VideoMarkedCell(video: video, detail: DS.Format.bytes(video.bytes), removeLabel: String(localized: "Keep")) {
                                withAnimation(DS.Motion.standard) { viewModel.keep(video) }
                            }
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    case .compress:
                        ForEach(viewModel.compressQueue) { video in
                            let saved = viewModel.estimatedSavings(for: video)
                            VideoMarkedCell(
                                video: video,
                                detail: saved > 0 ? "−\(DS.Format.bytes(saved))" : DS.Format.bytes(video.bytes),
                                removeLabel: String(localized: "Don't Compress")
                            ) {
                                withAnimation(DS.Motion.standard) { viewModel.keepFromCompression(video) }
                            }
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.s)
            .padding(.bottom, DS.Spacing.xl)
            .animation(DS.Motion.standard, value: viewModel.deleteQueue.map(\.id))
            .animation(DS.Motion.standard, value: viewModel.compressQueue.map(\.id))
        }
        .id(activeTab)
        .safeAreaInset(edge: .top, spacing: 0) {
            if hasTabs {
                tabs
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, DS.Spacing.xs)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay {
            if activeTab == .delete {
                if viewModel.deleteQueue.isEmpty, let cleaned {
                    DeletionDoneView(count: cleaned.count, bytes: cleaned.bytes, media: .videos)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if viewModel.deleteQueue.isEmpty {
                    DSEmptyState(
                        systemName: "checkmark",
                        tint: DS.Palette.Tint.keep,
                        title: String(localized: "Empty"),
                        message: String(localized: "Swipe a video left to delete it, or down to compress it")
                    )
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            switch activeTab {
            case .delete:
                if !viewModel.deleteQueue.isEmpty { deleteButton }
            case .compress:
                compressButton
            }
        }
        .dsScreenBackground()
        .dsToast($viewModel.toast)
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .animation(DS.Motion.standard, value: cleaned?.count)
        .animation(DS.Motion.standard, value: hasTabs)
        .fullScreenCover(item: $paywall) { source in
            PaywallView(source: source, unsortedCount: viewModel.remainingVideos.count)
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

    private var navigationTitle: String {
        if hasTabs { return String(localized: "Marked") }
        return cleaned == nil ? String(localized: "To Delete") : ""
    }

    // MARK: Tabs

    /// Each tab wears its action's color, so the choice reads before the button does.
    private var tabs: some View {
        DSSegmentedPicker(
            selection: $tab,
            options: [.delete, .compress],
            swatch: activeTab == .delete ? .delete : .grape
        ) { option, isSelected in
            HStack(spacing: 6) {
                Text(option == .delete ? "Delete" : "Compress")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text(String(option == .delete ? viewModel.deleteQueue.count : viewModel.compressQueue.count))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .padding(.horizontal, 7)
                    .frame(minHeight: 22)
                    .background(Capsule().fill(isSelected ? Color.white.opacity(0.22) : DS.Palette.surface))
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Delete

    private var deleteButton: some View {
        Button {
            ProGate.run(.videoDelete, paywall: $paywall) {
                Task { await clean() }
            }
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                if viewModel.isDeleting {
                    ProgressView().tint(DS.Swatch.delete.onFill)
                } else {
                    ProActionIcon()
                }
                Text("Delete \(viewModel.deleteQueue.count) videos · \(DS.Format.bytes(viewModel.deleteBytes))")
                    .contentTransition(.numericText())
            }
        }
        .buttonStyle(.dsDestructive)
        .disabled(viewModel.isDeleting)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }

    private func clean() async {
        let count = viewModel.deleteQueue.count
        let bytes = viewModel.deleteBytes
        await viewModel.deleteQueued(announce: false)
        // Still queued: the system prompt was declined.
        guard viewModel.deleteQueue.isEmpty else { return }
        cleaned = (count, bytes)
    }

    // MARK: Compress

    /// What happens next, so «Сжать» doesn't feel like a leap.
    private var compressNote: some View {
        let savings = viewModel.compressSavings
        return HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphBadge(glyph: .squeeze, swatch: .grape, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(savings > 0 ? "Frees up ≈ \(DS.Format.bytes(savings))" : "These videos are already small")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("You'll pick the quality in the next step. Space is freed once you delete the originals after compressing")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.s)
        .dsSurface(radius: DS.Radius.l)
        .accessibilityElement(children: .combine)
    }

    private var compressButton: some View {
        Button {
            DSHaptics.shared.play(.tap)
            // Back to the run that's still going, or a new one.
            if compressModel?.isBusy != true {
                compressModel = viewModel.makeCompressModel()
            }
            showsCompress = true
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: DS.Swatch.grape.onFill)
                Text("Compress \(viewModel.compressQueue.count) videos")
                    .contentTransition(.numericText())
            }
        }
        .buttonStyle(DSPrimaryButtonStyle(swatch: .grape))
        .disabled(viewModel.isDeleting)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }
}

/// Square video thumbnail: length and a number on a scrim band, a «back out» button on top.
private struct VideoMarkedCell: View {
    let video: LibraryVideo
    /// Size, or what compressing saves.
    let detail: String
    let removeLabel: String
    let onRemove: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)

        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { VideoThumbnail(asset: video.asset, pixelSide: 300) }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    Text(DS.Format.duration(video.duration))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                    Spacer(minLength: 0)
                    Text(detail)
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(DS.Palette.textOnColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                // Flat band keeps the numbers readable over any frame.
                .background(DS.Palette.scrim)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline) }
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(DS.Palette.scrim))
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.85))
                .padding(6)
                .accessibilityLabel(removeLabel)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Video \(DS.Format.duration(video.duration)), \(DS.Format.bytes(video.bytes))")
    }
}
