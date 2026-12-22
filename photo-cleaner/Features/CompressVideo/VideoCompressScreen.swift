import Photos
import SwiftUI

/// "Сжать видео", step 1: pick videos — heaviest first — then go to setup.
struct VideoCompressScreen: View {
    @State private var viewModel: VideoCompressViewModel

    /// A run started here that's still going (or unseen) opens straight on its progress.
    init() {
        let job = BackgroundJobs.shared.job(VideoCompressViewModel.self) { $0.ownsLibrary }
        _viewModel = State(initialValue: job ?? VideoCompressViewModel())
        _showsSetup = State(initialValue: job != nil)
    }
    @State private var showsSetup: Bool
    @State private var viewMode: DSViewMode = .grid
    @State private var isMenuOpen = false
    @State private var swipeSession = SwipeReviewSession<LibraryVideo>()

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .swipeReviewBackground(isSwiping)
            .navigationTitle(AppMode.compressVideos.title)
            .navigationBarTitleDisplayMode(.inline)
            // Card swipes must never pop the screen; the back button still works.
            .disablesSwipeBack(isSwiping)
            .toolbar {
                if isSwiping {
                    if swipeSession.source == swipeSource, swipeSession.done < swipeSession.total {
                        ToolbarItem(placement: .principal) {
                            SwipeCountHeader(
                                position: swipeSession.done + 1,
                                total: swipeSession.total,
                                done: swipeSession.done,
                                swatch: .ocean,
                                accessibilityPrefix: String(localized: "Video ")
                            )
                        }
                    }
                    if !viewModel.selection.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            SwipeCompressCounter(count: viewModel.selection.count, media: .videos, swatch: .ocean, tint: DS.Palette.accentInk, action: openSetup)
                        }
                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    }
                } else if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        // An icon keeps its width, so the title stays centered when it flips.
                        Button {
                            withAnimation(DS.Motion.standard) { viewModel.toggleSelectAll() }
                        } label: {
                            Image(systemName: viewModel.allSelected ? "checkmark.circle.fill" : "checkmark.circle")
                                .fontWeight(.semibold)
                                .foregroundStyle(DS.Palette.accentInk)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .accessibilityLabel(viewModel.allSelected ? Text("Deselect All") : Text("Select All"))
                    }
                }
                if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        // Grid ⇄ swipe lives in «…».
                        DSMoreButton(isOpen: isMenuOpen) {
                            withAnimation(DS.Motion.standard) { isMenuOpen.toggle() }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !isSwiping, !viewModel.selection.isEmpty {
                    selectionBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.8), value: viewModel.selection.isEmpty)
            .animation(DS.Motion.standard, value: viewMode)
            .overlay(alignment: .topTrailing) {
                if viewModel.libraryState == .ready {
                    DSActionMenuLayer(isOpen: $isMenuOpen) {
                        DSViewModeMenuRow(mode: $viewMode, swatch: .ocean)
                    }
                }
            }
            // Swipes have their own haptics.
            .sensoryFeedback(.selection, trigger: isSwiping ? nil : viewModel.selection) { old, new in
                old != nil && new != nil
            }
            .swipeModeTip(isEligible: viewModel.libraryState == .ready && viewMode == .grid, swatch: .ocean, mode: viewMode)
            .navigationDestination(isPresented: $showsSetup) {
                CompressFlowScreen(viewModel: viewModel)
            }
            .task { await viewModel.load() }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.libraryState {
        case .loading:
            ProgressView()

        case .denied:
            DSEmptyState(
                systemName: "video.badge.exclamationmark",
                tint: AppMode.compressVideos.tint,
                title: String(localized: "Video access needed"),
                message: String(localized: "Allow access to your library in Settings to compress videos")
            ) {
                Button("Open Settings", action: viewModel.openSettings)
                    .buttonStyle(DSPrimaryButtonStyle())
            }

        case .empty:
            DSEmptyState(
                systemName: "video.slash",
                tint: AppMode.compressVideos.tint,
                title: String(localized: "No videos"),
                message: String(localized: "When videos show up in your library, you can compress them here")
            )

        case .ready where viewMode == .swipe:
            swipeContent

        case .ready:
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.l) {
                    header
                        .dsAppear(index: 0)

                    LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                        ForEach(viewModel.videos) { video in
                            Button {
                                viewModel.toggle(video)
                            } label: {
                                VideoGridCell(video: video, isSelected: viewModel.selection.contains(video.id))
                            }
                            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
                            .accessibilityLabel("Video \(DS.Format.duration(video.duration)), \(DS.Format.bytes(video.bytes))")
                            .accessibilityAddTraits(viewModel.selection.contains(video.id) ? .isSelected : [])
                        }
                    }
                    .dsAppear(index: 1)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xl)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.reload() }
        }
    }

    private func openSetup() {
        viewModel.prepareSetup()
        showsSetup = true
    }

    // MARK: Swipes

    private var isSwiping: Bool { viewMode == .swipe && viewModel.libraryState == .ready }

    private let swipeKey = "compress-video"

    private var swipeSource: SwipeReviewSource {
        SwipeReviewSource(key: swipeKey, revision: viewModel.swipeRevision)
    }

    private var swipeContent: some View {
        SelectionSwipeView(
            session: swipeSession,
            source: swipeSource,
            items: { viewModel.videos },
            // The timeline runs along the bottom edge, under the date.
            style: .compress(.ocean, media: .videos, captionLift: 18),
            picks: .right,
            isSelected: { viewModel.selection.contains($0.id) },
            setSelected: { video, isOn in
                if viewModel.selection.contains(video.id) != isOn { viewModel.toggle(video) }
            },
            load: { video, pixels in
                // Size and resolution are already on the card's chips.
                await .asset(video.asset, pixels: pixels, subtitle: DS.Format.duration(video.duration))
            },
            caption: { video, direction in
                guard direction == .right else { return nil }
                guard let plan = viewModel.plan(for: video) else { return String(localized: "Already small") }
                return "≈ −\(DS.Format.bytes(max(0, video.bytes - plan.estimatedBytes)))"
            },
            vault: .asset { viewModel.forgetHidden($0.id) },
            accessory: { _, _ in EmptyView() },
            media: { video, content, isTop in
                VideoCardMedia(video: video, content: content, isTop: isTop, isMuted: true)
            },
            finish: { swipeFinish }
        )
    }

    private var swipeFinish: some View {
        let count = viewModel.selection.count
        return SwipeReviewFinish(
            mode: .compressVideos,
            title: String(localized: "You've seen all your videos"),
            message: count == 0
                ? String(localized: "Nothing selected for compression")
                : String(localized: "\(count) videos selected · \(DS.Format.bytes(viewModel.selectedBytes))"),
            onUndo: swipeSession.canUndo ? { undoLastSwipe() } : nil,
            onRestart: { swipeSession.restart() },
            onGrid: { viewMode = .grid }
        ) {
            if count > 0 {
                Button(action: openSetup) {
                    HStack(spacing: DS.Spacing.xs) {
                        DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: DS.Palette.onAccent)
                        Text("Compress \(count) videos")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle())
            }
        }
    }

    private func undoLastSwipe() {
        guard let step = swipeSession.popLast(),
              viewModel.selection.contains(step.item.id) != step.wasSelected else { return }
        viewModel.toggle(step.item)
    }

    // MARK: Header

    private var heroSwatch: DS.Swatch { AppMode.compressVideos.swatch }

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("Videos take up")
                    .dsFont(DS.Typography.overline)
                Text(DS.Format.bytes(viewModel.totalBytes))
                    .dsFont(DS.Typography.display)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.totalBytes)))
                Text("\(viewModel.videos.count) videos · largest first")
                    .dsFont(DS.Typography.caption)
            }
            .foregroundStyle(heroSwatch.onFill)
            Spacer(minLength: 0)
            ModeIllustration(mode: .compressVideos, size: 104)
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.m)
        .dsTile(heroSwatch, radius: DS.Radius.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Videos take up \(DS.Format.bytes(viewModel.totalBytes)), \(viewModel.videos.count) videos")
    }

    // MARK: Selection bar

    private var selectionBar: some View {
        HStack(spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.selection.count) videos")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.selection.count)))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(DS.Format.bytes(viewModel.selectedBytes))
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.selectedBytes)))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .animation(.snappy, value: viewModel.selection)

            Spacer(minLength: DS.Spacing.xs)

            Button(action: openSetup) {
                HStack(spacing: DS.Spacing.xs) {
                    Text("Next")
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
            .fixedSize()
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }
}

// MARK: - Grid cell

/// Thumbnail with duration, size, quality badges and a selection mark.
struct VideoGridCell: View {
    let video: LibraryVideo
    let isSelected: Bool

    var body: some View {
        Color.clear
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay { VideoThumbnail(asset: video.asset) }
            .overlay(alignment: .bottom) { footer }
            .overlay(alignment: .topLeading) { badge }
            .overlay(alignment: .topTrailing) {
                DSSelectionCheck(isOn: isSelected, swatch: .ocean, size: 24)
                    .padding(6)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(DS.Palette.accent, lineWidth: 3)
                    .opacity(isSelected ? 1 : 0)
            }
            .scaleEffect(isSelected ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.68), value: isSelected)
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
    }

    private var footer: some View {
        HStack(spacing: DS.Spacing.xxs) {
            Image(systemName: "play.fill")
                .font(.system(size: 8, weight: .black))
            Text(DS.Format.duration(video.duration))
            Spacer(minLength: 2)
            Text(DS.Format.bytes(video.bytes))
                .fontWeight(.bold)
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(DS.Palette.textOnColor)
        .padding(.horizontal, DS.Spacing.xs)
        .padding(.vertical, 5)
        // Flat band keeps the numbers readable over any frame.
        .background(DS.Palette.scrim)
    }

    @ViewBuilder
    private var badge: some View {
        let short = video.shortSide
        if short >= 1400 || video.asset.mediaSubtypes.contains(.videoHighFrameRate) {
            Text(video.asset.mediaSubtypes.contains(.videoHighFrameRate) ? "SLO-MO" : DS.Format.resolution(shortSide: short))
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.4)
                .foregroundStyle(DS.Palette.textOnColor)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(Capsule().fill(DS.Palette.scrim))
                .padding(6)
        }
    }
}

#Preview {
    NavigationStack { VideoCompressScreen() }
}
