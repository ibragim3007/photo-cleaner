import SwiftUI

/// «Свайп видео»: the heaviest videos first, playing right on the card.
/// Left — delete, right — keep, up — into an album (picked in a sheet), down — compress. Each button shows how much it frees;
/// the toolbar keeps the running total, and the summary confirms everything at once.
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
    /// «В альбом»: the sheet a swipe up opens.
    @State private var albumPicker = AlbumPicker()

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
                    if viewModel.hasProgress, tour == nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            SwipeResetToolbarButton { confirmsReset = true }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { freedButton }
                }
            }
            .dsToast($viewModel.toast)
            .swipeGuide(.videos, isEligible: viewModel.libraryState == .ready && viewModel.hasMoreCards)
            .onAppear { VideoCardPlayback.configureAudio(muted: viewModel.isMuted) }
            .onDisappear { VideoCardPlayback.configureAudio(muted: true) }
            .albumPicker(albumPicker)
            .task {
                await viewModel.load()
                // Albums ready before the first swipe up: the sheet opens with them in place.
                await AlbumShelf.shared.refresh()
            }
            .sheet(item: $paywall) { source in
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
                    noun: "видео",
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
                title: "Нужен доступ к видео",
                message: "Разрешите доступ к медиатеке в настройках, чтобы разобрать видео"
            ) {
                VStack(spacing: DS.Spacing.xs) {
                    Button("Открыть настройки", action: viewModel.openSettings)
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
                title: "Видео нет",
                message: "Когда в медиатеке появятся видео, их можно будет разобрать здесь"
            ) {
                if let tour {
                    TourContinueButton(swatch: .sunset, action: tour.onFinish)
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

    /// While the deck is up, its own full-screen mesh covers everything — skip the aurora
    /// behind it, whose 90pt blur the GPU would otherwise keep recompositing.
    @ViewBuilder
    private var background: some View {
        if viewModel.libraryState == .ready && viewModel.hasMoreCards {
            DS.Palette.background.ignoresSafeArea()
        } else {
            DSAuroraBackground()
        }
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
            confirm: albumPicker.swipeConfirm { $0.asset },
            accessory: { video, content in
                VideoCardActions(video: video, preview: content?.image, viewModel: viewModel)
            },
            media: { video, content, isTop in
                VideoCardMedia(video: video, content: content, isTop: isTop, isMuted: viewModel.isMuted)
            }
        )
    }

    private var loadingView: some View {
        VStack(spacing: DS.Spacing.l) {
            ModeIllustration(mode: .swipeVideos, size: 120, showsSparkles: true)
                .padding(DS.Spacing.l)
                .dsGlossy(.sunset, radius: 40)
                .phaseAnimator([false, true]) { view, phase in
                    view.scaleEffect(phase ? 1.03 : 0.97)
                } animation: { _ in .easeInOut(duration: 1.1) }

            VStack(spacing: DS.Spacing.xxs) {
                Text("Ищем тяжёлые видео")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Считаем, сколько места занимает каждое")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            ProgressView()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, DS.Spacing.xxl)
    }

    // MARK: Toolbar

    /// Try-out: card out of its few. Free: today's video out of the daily limit.
    /// Premium: place in the whole library.
    @ViewBuilder
    private var progressHeader: some View {
        if let count = viewModel.tour {
            SwipeCountHeader(position: count.position, total: count.limit, done: count.used, swatch: .sunset, accessibilityPrefix: "Видео ")
        } else {
            let quota = viewModel.quota
            let isDaily = !quota.isUnlimited
            let total = isDaily ? quota.limit : viewModel.videos.count
            let done = isDaily ? quota.used : viewModel.currentIndex
            SwipeCountHeader(
                position: min(done + 1, total),
                total: total,
                done: done,
                swatch: .sunset,
                accessibilityPrefix: isDaily ? "Сегодня видео " : "Видео "
            )
        }
    }

    /// Running total of what the queued actions free; opens the summary.
    private var freedButton: some View {
        let hasQueue = viewModel.hasQueue
        let approximate = viewModel.compressSavings > 0

        return NavigationLink {
            VideoQueueReviewScreen(viewModel: viewModel)
        } label: {
            HStack(spacing: 6) {
                DSGlyphView(
                    glyph: .feather,
                    size: 17,
                    weight: 0.11,
                    style: hasQueue ? AnyShapeStyle(DS.Swatch.sunset.gradient) : AnyShapeStyle(DS.Palette.textTertiary)
                )
                if hasQueue {
                    Text((approximate ? "≈ " : "") + DS.Format.bytes(viewModel.freedBytes))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(viewModel.freedBytes)))
                        .foregroundStyle(DS.Palette.Tint.sunset)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .padding(.horizontal, 4)
            .animation(.snappy, value: viewModel.freedBytes)
        }
        .disabled(!hasQueue)
        .accessibilityLabel(hasQueue ? "Освободится \(DS.Format.bytes(viewModel.freedBytes)). Открыть итог" : "Пока ничего не выбрано")
    }

    // MARK: Try-out

    /// The try-out's videos are swiped (or the library ran out first): the usual summary, then home.
    private func tourFinish(_ tour: OnboardingTour) -> some View {
        SwipeTourFinish(
            mode: .swipeVideos,
            swiped: viewModel.tour?.used ?? 0,
            noun: "видео",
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
                DSProgressRing(progress: 1, swatch: .sunset, lineWidth: 16) {
                    VStack(spacing: 0) {
                        Text("\(quota.used)")
                            .font(.system(size: 48, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text("видео сегодня")
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                }
                .frame(width: 170, height: 170)
                .padding(.top, DS.Spacing.xl)
                .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text("На сегодня всё!")
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text("Ещё \(quota.nextLimit) видео — \(DS.Format.countdown(to: quota.renewsAt, from: context.date))")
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
                        Label("Вернуть последнее видео", systemImage: "arrow.uturn.backward")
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
                    DSSectionHeader(title: "Все видео просмотрены", subtitle: "Осталось подтвердить удаление и сжатие")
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

                ModeIllustration(mode: .swipeVideos, size: 150, showsSparkles: true)
                    .padding(DS.Spacing.xl)
                    .dsGlossy(.sunset, radius: 44)
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text("Всё чисто")
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("Вы просмотрели все видео")
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .dsAppear(index: 1)

                Spacer()

                Button("На главную") { dismiss() }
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
            viewModel.toast = DSToastMessage(symbol: "arrow.counterclockwise", text: "Начинаем заново", swatch: .sunset)
        }
    }
}

// MARK: - Review

/// The summary as its own page, reachable from the toolbar at any point of the deck.
struct VideoQueueReviewScreen: View {
    @Bindable var viewModel: VideoSwipeViewModel

    var body: some View {
        ScrollView {
            VideoSwipeSummary(viewModel: viewModel)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xl)
                .opacity(viewModel.hasQueue ? 1 : 0)
        }
        .scrollIndicators(.hidden)
        .overlay {
            if !viewModel.hasQueue {
                DSEmptyState(
                    systemName: "checkmark",
                    tint: DS.Palette.Tint.keep,
                    title: "Пока пусто",
                    message: "Свайпните видео влево, чтобы удалить, или вниз, чтобы сжать"
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(DS.Motion.standard, value: viewModel.hasQueue)
        .dsScreenBackground()
        .dsToast($viewModel.toast)
        .navigationTitle("Итог")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { VideoSwipeScreen() }
}
