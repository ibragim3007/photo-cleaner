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
    @State private var swipeSession = SwipeReviewSession()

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
                    if swipeProgress.done < swipeProgress.total {
                        ToolbarItem(placement: .principal) {
                            SwipeCountHeader(
                                position: min(swipeProgress.done + 1, swipeProgress.total),
                                total: swipeProgress.total,
                                done: swipeProgress.done,
                                swatch: .grape,
                                accessibilityPrefix: "Видео "
                            )
                        }
                    }
                    if !viewModel.selection.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            SwipeCompressCounter(count: viewModel.selection.count, noun: "видео", swatch: .grape, tint: DS.Palette.Tint.grape, action: openSetup)
                        }
                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    }
                } else if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(viewModel.allSelected ? "Снять" : "Все") {
                            withAnimation(DS.Motion.standard) { viewModel.toggleSelectAll() }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(DS.Palette.Tint.grape)
                        .contentTransition(.interpolate)
                    }
                }
                if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        DSViewModeToggle(mode: $viewMode, swatch: .grape)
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
            // Swipes have their own haptics.
            .sensoryFeedback(.selection, trigger: viewModel.selection) { _, _ in !isSwiping }
            .swipeModeTip(isEligible: viewModel.libraryState == .ready && viewMode == .grid, swatch: .grape, mode: viewMode)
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
                tint: DS.Palette.Tint.grape,
                title: "Нужен доступ к видео",
                message: "Разрешите доступ к медиатеке в настройках, чтобы сжимать видео"
            ) {
                Button("Открыть настройки", action: viewModel.openSettings)
                    .buttonStyle(DSPrimaryButtonStyle(swatch: .grape))
            }

        case .empty:
            DSEmptyState(
                systemName: "video.slash",
                tint: DS.Palette.Tint.grape,
                title: "Видео нет",
                message: "Когда в медиатеке появятся видео, их можно будет сжать здесь"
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
                            .accessibilityLabel("Видео \(DS.Format.duration(video.duration)), \(DS.Format.bytes(video.bytes))")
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

    private var swipeProgress: (done: Int, total: Int) {
        let live = Set(viewModel.videos.map(\.id))
        guard swipeSession.isDealt(for: swipeKey) else { return (0, live.count) }
        return (max(0, live.count - swipeSession.remaining(in: live).count), live.count)
    }

    private var swipeContent: some View {
        SelectionSwipeView(
            session: $swipeSession,
            key: swipeKey,
            items: viewModel.videos,
            // The timeline runs along the bottom edge, under the date.
            style: .compress(.grape, noun: "видео", captionLift: 18),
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
                guard let plan = viewModel.plan(for: video) else { return "Уже лёгкое" }
                return "≈ −\(DS.Format.bytes(max(0, video.bytes - plan.estimatedBytes)))"
            },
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
            title: "Все видео просмотрены",
            message: count == 0
                ? "Ничего не выбрано для сжатия"
                : "Выбрано \(count) видео · \(DS.Format.bytes(viewModel.selectedBytes))",
            onUndo: swipeSession.history.isEmpty ? nil : { undoLastSwipe() },
            onRestart: { swipeSession.restart(ids: viewModel.videos.map(\.id)) },
            onGrid: { viewMode = .grid }
        ) {
            if count > 0 {
                Button(action: openSetup) {
                    HStack(spacing: DS.Spacing.xs) {
                        DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: .white)
                        Text("Сжать \(count) видео")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: .grape))
            }
        }
    }

    private func undoLastSwipe() {
        guard let step = swipeSession.popLast(),
              let video = viewModel.videos.first(where: { $0.id == step.id }),
              viewModel.selection.contains(video.id) != step.wasSelected else { return }
        viewModel.toggle(video)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("Видео занимают")
                    .dsFont(DS.Typography.overline)
                    .foregroundStyle(.white.opacity(0.8))
                Text(DS.Format.bytes(viewModel.totalBytes))
                    .dsFont(DS.Typography.display)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.totalBytes)))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                Text("\(viewModel.videos.count) видео · тяжёлые сверху")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
            ModeIllustration(mode: .compressVideos, size: 104, showsSparkles: true)
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.m)
        .dsGlossy(.grape, radius: DS.Radius.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Видео занимают \(DS.Format.bytes(viewModel.totalBytes)), \(viewModel.videos.count) видео")
    }

    // MARK: Selection bar

    private var selectionBar: some View {
        HStack(spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.selection.count) видео")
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
                    Text("Далее")
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: .grape))
            .fixedSize()
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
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
                DSSelectionCheck(isOn: isSelected, swatch: .grape, size: 24)
                    .padding(6)
            }
            .overlay {
                // Selected tint.
                DS.Swatch.grape.gradient
                    .opacity(isSelected ? 0.18 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(DS.Swatch.grape.gradient, lineWidth: 3)
                    .opacity(isSelected ? 1 : 0)
            }
            .shadow(color: DS.Swatch.grape.glow.opacity(isSelected ? 0.35 : 0), radius: 8, y: 4)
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
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.xs)
        .padding(.top, DS.Spacing.l)
        .padding(.bottom, 6)
        .background {
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
    }

    @ViewBuilder
    private var badge: some View {
        let short = video.shortSide
        if short >= 1400 || video.asset.mediaSubtypes.contains(.videoHighFrameRate) {
            Text(video.asset.mediaSubtypes.contains(.videoHighFrameRate) ? "SLO-MO" : DS.Format.resolution(shortSide: short))
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.4)
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(Capsule().fill(.black.opacity(0.35)))
                .background(.ultraThinMaterial, in: Capsule())
                .padding(6)
        }
    }
}

#Preview {
    NavigationStack { VideoCompressScreen() }
}
