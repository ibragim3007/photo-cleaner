import SwiftUI

/// «Свайп видео»: the heaviest videos first, playing right on the card.
/// Left — delete, right — keep, up — share, down — into an album (picked in a sheet);
/// compress has its own button. The layout is the user's to change (`SwipeGestures`).
/// The trash button opens «Отмеченные»: delete and compress tabs, each confirmed there.
///
/// Opened from onboarding with a `tour`, it deals only `OnboardingTour.cardCount` cards,
/// then shows the usual summary and «Продолжить» to the home screen.
struct VideoSwipeScreen: View {
    @State private var viewModel: VideoSwipeViewModel
    /// Kept from the first init, so the try-out doesn't vanish mid-way.
    @State private var tour: OnboardingTour?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var paywall: PaywallSource?
    @State private var confirmsReset = false
    /// «В альбом»: the sheet the album swipe opens.
    @State private var albumPicker = AlbumPicker()
    @State private var sharer = SwipeSharer()
    /// «Отмеченные»: what the swipes queued, opened from the trash button.
    @State private var showsMarked = false
    /// «Настроить свайпы» from the «…» menu.
    @State private var showsGestures = false

    init(tour: OnboardingTour? = nil) {
        _viewModel = State(initialValue: VideoSwipeViewModel(tourLimit: tour == nil ? nil : OnboardingTour.cardCount))
        _tour = State(initialValue: tour)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { background }
            .navigationBarTitleDisplayMode(.inline)
            // Card swipes must never pop the screen; the back button still works.
            .disablesSwipeBack()
            .toolbar {
                if viewModel.libraryState == .ready, !viewModel.videos.isEmpty {
                    if viewModel.hasMoreCards {
                        ToolbarItem(placement: .principal) { progressHeader }
                    }
                    // While dealing, reset sits in the deck's «…» menu.
                    if !viewModel.hasMoreCards, viewModel.hasProgress, tour == nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            SwipeResetToolbarButton { confirmsReset = true }
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $showsMarked) {
                VideoMarkedScreen(viewModel: viewModel)
            }
            .navigationDestination(isPresented: $showsGestures) { SwipeGesturesScreen() }
            .dsToast($viewModel.toast)
            .swipeGuide(.videos, isEligible: viewModel.libraryState == .ready && viewModel.hasMoreCards)
            .onAppear { VideoCardPlayback.configureAudio(muted: viewModel.isMuted) }
            .onDisappear { VideoCardPlayback.configureAudio(muted: true) }
            .albumPicker(albumPicker)
            .task {
                await viewModel.load()
                // Albums ready before the first album swipe: the sheet opens with them in place.
                await AlbumShelf.shared.refresh()
            }
            .fullScreenCover(item: $paywall) { source in
                PaywallView(source: source, unsortedCount: viewModel.remainingVideos.count)
            }
            .sheet(isPresented: $confirmsReset) {
                SwipeResetSheet(
                    summary: SwipeResetSummary(
                        kept: viewModel.keptCount,
                        delete: viewModel.deleteQueue.count,
                        compress: viewModel.compressQueue.count,
                        swiped: viewModel.history.count
                    ),
                    media: .videos,
                    swatch: .sunset,
                    onConfirm: reset
                )
            }
            // The free videos just ran out: let the limit screen land, then offer Premium.
            .onChange(of: viewModel.quota.isExhausted) { wasExhausted, isExhausted in
                // The try-out ends on its own summary — no paywall on the way.
                guard !wasExhausted, isExhausted, viewModel.hasMoreInLibrary, tour == nil else { return }
                PaywallAnalytics.limitReached(viewModel.quota)
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    guard viewModel.quota.isExhausted, paywall == nil else { return }
                    paywall = .videoLimit
                }
            }
            // A new day brings new videos — even with the screen left open overnight.
            .task(id: viewModel.quota.renewsAt) {
                let wait = viewModel.quota.renewsAt.timeIntervalSinceNow + 1
                try? await Task.sleep(for: .seconds(max(1, wait)))
                withAnimation(DS.Motion.standard) { viewModel.quota.rollOverIfNeeded() }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                withAnimation(DS.Motion.standard) { viewModel.quota.rollOverIfNeeded() }
            }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.libraryState {
        case .loading:
            loadingView

        case .denied:
            DSEmptyState(
                systemName: "video.badge.exclamationmark",
                tint: DS.Palette.Tint.sunset,
                title: String(localized: "Video access needed"),
                message: String(localized: "Allow access to your library in Settings to sort your videos")
            ) {
                VStack(spacing: DS.Spacing.xs) {
                    Button("Open Settings", action: viewModel.openSettings)
                        .buttonStyle(DSPrimaryButtonStyle())
                    if let tour {
                        TourContinueButton(isQuiet: true, action: tour.onFinish)
                    }
                }
            }

        case .empty:
            DSEmptyState(
                systemName: "video.slash",
                tint: DS.Palette.Tint.sunset,
                title: String(localized: "No videos"),
                message: String(localized: "When videos show up in your library, you can sort them here")
            ) {
                if let tour {
                    TourContinueButton(swatch: .ocean, action: tour.onFinish)
                }
            }

        case .ready:
            if viewModel.hasMoreCards {
                deck
                    .transition(.opacity)
            } else if let tour {
                tourFinish(tour)
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
            } else if viewModel.quota.isExhausted, viewModel.hasMoreInLibrary {
                dailyLimitView
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
            } else {
                doneView
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
        }
    }

    private var background: some View {
        DS.Palette.background.ignoresSafeArea()
    }

    private var deck: some View {
        SwipeDeck(
            items: Array(viewModel.dealtVideos),
            style: .videos.customized(),
            load: { video, size in
                let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
                return await viewModel.cardContent(for: video, targetSize: pixels)
            },
            onSwipe: { video, direction in
                let album = direction == .up ? albumPicker.takeChoice(for: video.asset) : nil
                viewModel.swipe(video, direction, album: album)
            },
            canUndo: viewModel.canUndo,
            onUndo: { viewModel.undo() },
            caption: { video, direction in viewModel.caption(for: video, direction) },
            vault: .asset { viewModel.forgetHidden($0.id) },
            confirms: [albumPicker.swipeConfirm { $0.asset }, sharer.swipeConfirm { $0.asset }],
            trashButton: SwipeTrashButton(
                count: viewModel.deleteQueue.count,
                size: DS.Format.bytes(viewModel.deleteBytes),
                compressCount: viewModel.compressQueue.count,
                open: { showsMarked = true }
            ),
            accessory: { video, _ in
                muteButton
                SwipeCardActions(asset: video.asset, sharer: sharer)
                if tour == nil {
                    SwipeCustomizeRow { showsGestures = true }
                }
                if viewModel.hasProgress, tour == nil {
                    DSMenuDivider()
                    Button(role: .destructive) {
                        DSHaptics.shared.play(.tap)
                        confirmsReset = true
                    } label: {
                        DSMenuLabel(title: String(localized: "Start over"), glyph: .restart, swatch: .delete)
                    }
                }
            },
            media: { video, content, isTop in
                VideoCardMedia(video: video, content: content, isTop: isTop, isMuted: viewModel.isMuted, showsChips: false)
            }
        )
        .safeAreaInset(edge: .top, spacing: 0) {
            if viewModel.tour == nil { SwipeDailyProgress(fraction: dailyFraction) }
        }
    }

    /// Free: today's videos out of the limit. Premium: place in the whole library.
    private var dailyFraction: Double {
        let quota = viewModel.quota
        if !quota.isUnlimited { return quota.progress }
        return viewModel.videos.isEmpty ? 0 : Double(viewModel.currentIndex) / Double(viewModel.videos.count)
    }

    /// «Включить звук» in the «…» menu. The choice sticks, so it's rarely needed twice.
    private var muteButton: some View {
        Button {
            viewModel.isMuted.toggle()
            VideoCardPlayback.configureAudio(muted: viewModel.isMuted)
        } label: {
            DSMenuLabel(
                title: viewModel.isMuted ? String(localized: "Unmute") : String(localized: "Mute"),
                glyph: viewModel.isMuted ? .soundOn : .soundOff,
                swatch: .sky
            )
        }
    }

    private var loadingView: some View {
        VStack(spacing: DS.Spacing.l) {
            ModeIllustration(mode: .swipeVideos, size: 120)
                .padding(DS.Spacing.l)
                .dsTile(AppMode.swipeVideos.swatch, radius: DS.Radius.xl)

            VStack(spacing: DS.Spacing.xxs) {
                Text("Looking for large videos")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Measuring how much space each one takes")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            ProgressView()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, DS.Spacing.xxl)
    }

    // MARK: Toolbar

    /// Try-out: card out of its few. Otherwise a plain title like the photo deck's;
    /// how far along it is shows in the bar under the toolbar (and VoiceOver reads the count).
    @ViewBuilder
    private var progressHeader: some View {
        if let count = viewModel.tour {
            SwipeCountHeader(position: count.position, total: count.limit, done: count.used, swatch: .ocean, accessibilityPrefix: String(localized: "Video "))
        } else {
            let quota = viewModel.quota
            let isDaily = !quota.isUnlimited
            let total = isDaily ? quota.limit : viewModel.videos.count
            let done = isDaily ? quota.used : viewModel.currentIndex
            Text("All Videos")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(isDaily ? Text("Today \(min(done + 1, total)) of \(total)") : Text("\(min(done + 1, total)) of \(total)"))
        }
    }

    // MARK: Try-out

    /// The try-out's videos are swiped (or the library ran out first): the usual summary, then home.
    private func tourFinish(_ tour: OnboardingTour) -> some View {
        SwipeTourFinish(
            mode: .swipeVideos,
            swiped: viewModel.tour?.used ?? 0,
            media: .videos,
            hasQueue: viewModel.hasQueue,
            freed: viewModel.freedSoFar,
            onContinue: tour.onFinish
        ) {
            if viewModel.hasQueue {
                VideoSwipeSummary(viewModel: viewModel)
            }
        }
    }

    // MARK: Daily limit

    /// Today's free videos are swiped: count down to tomorrow, offer Premium,
    /// and keep the queued videos one tap from being confirmed.
    private var dailyLimitView: some View {
        let quota = viewModel.quota

        return ScrollView {
            VStack(spacing: DS.Spacing.xl) {
                DSProgressRing(progress: 1, swatch: .ocean, lineWidth: 16) {
                    VStack(spacing: 0) {
                        Text("\(quota.used)")
                            .font(.system(size: 48, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text("videos today")
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                }
                .frame(width: 170, height: 170)
                .padding(.top, DS.Spacing.xl)
                .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text("That's all for today!")
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text("\(quota.nextLimit) more videos \(DS.Format.countdown(to: quota.renewsAt, from: context.date))")
                    }
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)

                    if quota.streak > 0 {
                        SwipeStreakChip(days: quota.streak)
                            .padding(.top, DS.Spacing.xs)
                    }
                }
                .dsAppear(index: 1)

                PremiumUpsellCard {
                    DSHaptics.shared.play(.tap)
                    paywall = .videoDone
                }
                .dsAppear(index: 2)

                if viewModel.hasQueue {
                    VideoSwipeSummary(viewModel: viewModel)
                }

                if viewModel.canUndo {
                    Button {
                        DSHaptics.shared.play(.undo)
                        withAnimation(DS.Motion.standard) { _ = viewModel.undo() }
                    } label: {
                        Label("Undo Last Video", systemImage: "arrow.uturn.backward")
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                    .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xl)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Done

    @ViewBuilder
    private var doneView: some View {
        if viewModel.hasQueue {
            ScrollView {
                VStack(spacing: DS.Spacing.l) {
                    DSSectionHeader(title: String(localized: "You've seen all your videos"), subtitle: String(localized: "Just confirm deleting and compressing"))
                        .padding(.top, DS.Spacing.xs)
                        .dsAppear(index: 0)
                    VideoSwipeSummary(viewModel: viewModel)
                    resetLink
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xl)
            }
            .scrollIndicators(.hidden)
        } else {
            VStack(spacing: DS.Spacing.xl) {
                Spacer()

                ModeIllustration(mode: .swipeVideos, size: 150)
                    .padding(DS.Spacing.xl)
                    .dsTile(AppMode.swipeVideos.swatch, radius: DS.Radius.xl)
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text("All clean")
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("You've gone through all your videos")
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .dsAppear(index: 1)

                Spacer()

                Button("Back to Home") { dismiss() }
                    .buttonStyle(.dsSecondary)

                resetLink
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.l)
        }
    }
}

extension VideoSwipeScreen {
    @ViewBuilder
    fileprivate var resetLink: some View {
        if viewModel.hasProgress, tour == nil {
            SwipeResetLink { confirmsReset = true }
        }
    }

    /// Lets the sheet slide away, then deals every video again, heaviest first.
    fileprivate func reset() {
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            DSHaptics.shared.play(.deal)
            await viewModel.resetProgress()
            viewModel.toast = DSToastMessage(symbol: "arrow.counterclockwise", text: String(localized: "Starting over"), swatch: .ocean)
        }
    }
}

#Preview {
    NavigationStack { VideoSwipeScreen() }
}
