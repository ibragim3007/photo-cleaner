import SwiftUI
import Photos
import UIKit

/// "Свайп фото": swipe left to queue for deletion, right to keep,
/// up to share, down to keep and put it in an album (picked in a sheet). Compressing waits
/// off the board. The layout is the user's to change (`SwipeGestures`).
///
/// Opened from onboarding with a `tour`, it deals only `OnboardingTour.cardCount` cards,
/// then opens the marked photos as a ticked grid with one delete button
/// (`OnboardingTourReview`); once they're deleted, onboarding goes on by itself.
struct PhotoSwipeScreen: View {
    @StateObject private var viewModel: PhotoViewModel
    /// Kept from the first init, so the try-out doesn't vanish mid-way.
    @State private var tour: OnboardingTour?
    /// The try-out's photos marked for deletion, as they were when its review opened.
    @State private var tourMarked: [PHAsset]?
    @State private var isTourCleaned = false
    @State private var isTourOver = false
    /// Space freed by «Удалить» on this screen.
    @State private var freedBytes: Int64 = 0
    /// «В альбом»: the sheet the album swipe opens.
    @State private var albumPicker = AlbumPicker()
    @State private var sharer = SwipeSharer()
    @State private var compressModel: PhotoCompressViewModel?
    @State private var showsCompress = false
    /// The compress flow pushed over the queue screen rather than over the deck.
    @State private var showsCompressFromQueue = false
    private var isCompressShown: Bool { showsCompress || showsCompressFromQueue }
    @State private var showsTrash = false
    /// «Настроить свайпы» from the «…» menu.
    @State private var showsGestures = false
    @State private var isPickerOpen = false
    @State private var paywall: PaywallRequest?
    @State private var premium = PremiumAccess.shared
    @State private var confirmsReset = false
    /// Today's gift, being opened over the screen.
    @State private var openedGift: SwipeGift?
    /// The swipe bar's prize: three compressions for swiping through today's portion.
    @State private var compressGift = CompressGift.shared
    @State private var showsCompressGift = false
    /// A cleanup with the prize waiting: «Удалено» opens, with «Открыть подарок» on it.
    @State private var cleanup: CleanupResult?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.goHome) private var goHome

    /// - Parameter period: the deck to open with; `nil` for the one picked last time.
    init(tour: OnboardingTour? = nil, period: SwipePeriod? = nil) {
        _viewModel = StateObject(wrappedValue: PhotoViewModel(
            tourLimit: tour == nil ? nil : OnboardingTour.cardCount, opening: period
        ))
        _tour = State(initialValue: tour)
    }

    private var isRunningInPreviews: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    var body: some View {
        Group {
            if isRunningInPreviews {
                PreviewDeckHost()
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { periodPicker }
        .background { background }
        .navigationBarTitleDisplayMode(.inline)
        // Card swipes must never pop the screen; the back button still works.
        .disablesSwipeBack()
        .toolbar {
            if !isRunningInPreviews, viewModel.authorization.isGranted {
                if let count = viewModel.tour {
                    // The try-out has no periods: just how far along it is.
                    // A small library may have fewer photos than the try-out deals.
                    if viewModel.hasMoreCards {
                        ToolbarItem(placement: .principal) {
                            SwipeCountHeader(position: count.position, total: min(count.limit, count.used + viewModel.remainingAssets.count), done: count.used, swatch: .ocean, accessibilityPrefix: String(localized: "Photo "))
                        }
                    } else if showsTourReview, !viewModel.deletionQueue.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            // The way on without deleting; the photos stay marked for later.
                            Button("Later") {
                                DSHaptics.shared.play(.tap)
                                finishTour()
                            }
                            .foregroundStyle(DS.Palette.textSecondary)
                            .disabled(viewModel.isCleaning)
                            .accessibilityLabel("Don't Delete Yet")
                        }
                    }
                } else {
                    ToolbarItem(placement: .principal) { periodButton }
                    if viewModel.quota.isPaused, viewModel.canUndo, !viewModel.hasMoreCards {
                        ToolbarItem(placement: .topBarTrailing) {
                            // «Вернуть последнее фото» lives up here, out of the steps' way.
                            Button {
                                DSHaptics.shared.play(.undo)
                                withAnimation(DS.Motion.standard) { _ = viewModel.undo() }
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(DS.Palette.textSecondary)
                                    .padding(.horizontal, 2)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Undo Last Photo")
                        }
                    }
                    if viewModel.quota.isPaused, viewModel.hasProgress {
                        ToolbarItem(placement: .topBarTrailing) {
                            // A paused deck has its own queue actions but no reset link.
                            SwipeResetToolbarButton { confirmsReset = true }
                        }
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showsTrash) {
            // The trash is the one place for everything the swipes marked: delete and compress.
            DeletionQueueView(viewModel: viewModel) { openCompress(fromQueue: true) }
                .navigationDestination(isPresented: $showsCompressFromQueue) { compressScreen }
        }
        .navigationDestination(isPresented: $showsCompress) { compressScreen }
        .navigationDestination(isPresented: $showsGestures) { SwipeGesturesScreen() }
        .navigationDestination(item: $cleanup) { result in
            // «Продолжить» (or «Позже» on the gift) comes back here, to «До завтра».
            DeletionDoneView(count: result.count, bytes: result.bytes) { cleanup = nil }
        }
        .fullScreenCover(isPresented: $showsCompressGift) {
            CompressGiftReveal(
                onCompress: {
                    showsCompressGift = false
                    CompressGiftReveal.openVideoCompression()
                },
                onClose: { showsCompressGift = false }
            )
        }
        .onChange(of: isCompressShown) { _, isShown in
            // Left mid-run: it goes on behind the snackbar and comes back below once it ends.
            guard !isShown, let model = compressModel, !model.isBusy else { return }
            viewModel.absorb(model)
            compressModel = nil
        }
        // A run that went on behind the snackbar is over: take its outcome.
        .onChange(of: compressModel?.isBusy) { wasBusy, isBusy in
            guard wasBusy == true, isBusy == false, !isCompressShown, let model = compressModel else { return }
            viewModel.absorb(model)
            compressModel = nil
        }
        .dsToast($viewModel.toast)
        .fullScreenCover(item: $paywall) { request in
            PaywallView(source: request.source, subject: request.subject)
        }
        .overlay {
            if let openedGift {
                SwipeGiftReveal(
                    gift: openedGift,
                    onStart: { closeGift(startsSwiping: true) },
                    onClose: { closeGift(startsSwiping: false) }
                )
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .toolbar(openedGift == nil ? .automatic : .hidden, for: .navigationBar)
        .sheet(isPresented: $confirmsReset) {
            SwipeResetSheet(summary: resetSummary, media: .photos, swatch: .ocean, onConfirm: reset)
        }
        // The free portion just ran out.
        .onChange(of: viewModel.quota.isExhausted) { wasExhausted, isExhausted in
            // The try-out ends on its own summary — no paywall on the way.
            guard !wasExhausted, isExhausted, tour == nil else { return }
            // The bar filled up: the prize at the end of the bar is earned.
            compressGift.earn()
            // Premium is offered on «До завтра», once the marked photos and the gift are dealt with.
            PaywallAnalytics.limitReached(viewModel.quota)
        }
        .swipeGuide(.photos, isEligible: !isRunningInPreviews && viewModel.authorization.isGranted && viewModel.hasMoreCards)
        .albumPicker(albumPicker)
        .task {
            guard !isRunningInPreviews else { return }
            await viewModel.onAppear()
            // Swiped through earlier today: the prize is still there to open.
            if tour == nil, viewModel.quota.isExhausted { compressGift.earn() }
            // Albums ready before the first album swipe: the sheet opens with them in place.
            await AlbumShelf.shared.refresh()
            // Warm up the period counts: the picker opens with them ready.
            await viewModel.refreshCatalog()
        }
        .onDisappear { viewModel.cancelCatalogBuild() }
        // A new day brings a new portion — even with the screen left open overnight.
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

    /// The flat screen background, with the deck up or not.
    private var background: some View {
        DS.Palette.background.ignoresSafeArea()
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.authorization {
        case .notDetermined:
            ProgressView()

        case .denied, .restricted:
            DSEmptyState(
                systemName: "photo.badge.exclamationmark",
                tint: DS.Palette.accent,
                title: String(localized: "Photo access needed"),
                message: String(localized: "Allow access in Settings to start cleaning")
            ) {
                VStack(spacing: DS.Spacing.xs) {
                    Button("Open Settings", action: viewModel.openSettings)
                        .buttonStyle(.dsPrimary)
                    if let tour {
                        TourContinueButton(isQuiet: true, action: tour.onFinish)
                    }
                }
            }

        case .authorized, .limited:
            if viewModel.hasMoreCards {
                SwipeDeck(
                    items: viewModel.dealtAssets.map(AssetItem.init),
                    style: .photos.customized(),
                    load: { item, size in
                        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
                        return await viewModel.cardContent(for: item.asset, targetSize: pixels)
                    },
                    onSwipe: { item, direction in
                        switch direction {
                        case .left: viewModel.swipeLeftDelete(item.asset)
                        case .right: viewModel.swipeRightKeep(item.asset)
                        case .up: viewModel.swipeUp(item.asset, into: albumPicker.takeChoice(for: item.asset))
                        case .down: viewModel.swipeDownCompress(item.asset)
                        }
                    },
                    canUndo: viewModel.canUndo,
                    onUndo: { viewModel.undo() },
                    vault: .asset { viewModel.forgetHidden($0.asset) },
                    confirms: [albumPicker.swipeConfirm { $0.asset }, sharer.swipeConfirm { $0.asset }],
                    trashButton: SwipeTrashButton(
                        count: viewModel.deletionQueue.count,
                        size: viewModel.spaceToBeFreedFormatted,
                        compressCount: viewModel.compressQueue.count,
                        open: { showsTrash = true }
                    ),
                    header: viewModel.tour == nil ? AnyView(dailyProgress) : nil
                ) { item, _ in
                    SwipeCardActions(asset: item.asset, sharer: sharer)
                    if viewModel.tour == nil {
                        SwipeCustomizeRow { showsGestures = true }
                    }
                    sessionActions
                }
                // A new period deals a fresh pile.
                .id(viewModel.period)
                .transition(.opacity)
            } else if viewModel.isLoading || !viewModel.hasLoaded {
                ProgressView()
            } else if let tour {
                tourFinish(tour)
                    .onAppear { OnboardingAnalytics.tourCompleted(swiped: viewModel.tour?.used ?? 0) }
                    .transition(.opacity)
            } else if viewModel.quota.isPaused, viewModel.quota.canCollectGift {
                giftWaitingView
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else if viewModel.quota.isPaused {
                dailyDoneView
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else {
                doneView
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
    }

    // MARK: Daily progress

    /// One bar for today's swipes; free users see the compression gift at the end.
    private var dailyProgress: some View {
        let quota = viewModel.quota
        // Today's swipe gift is still closed: no portion yet to measure.
        let hasPortion = !quota.isUnlimited && !quota.canCollectGift
        let gift: SwipeDailyProgress.GiftMark? = !compressGift.isOffered || !hasPortion
            ? nil
            : compressGift.isOpenedToday ? .opened : compressGift.isReady ? .ready : .locked
        let note: String? = switch gift {
        // The box right above says what it leads to.
        case .locked: String(localized: "\(quota.remaining) more")
        case .ready: String(localized: "Gift unlocked")
        case .opened: String(localized: "Gift opened")
        case nil: nil
        }
        return SwipeDailyProgress(fraction: quota.progress, note: note, gift: gift)
    }

    // MARK: Toolbar

    private var periodButton: some View {
        SwipePeriodButton(
            period: viewModel.period,
            quota: viewModel.quota,
            position: viewModel.quota.position(hasCardUp: viewModel.hasMoreCards),
            isOpen: isPickerOpen
        ) {
            setPicker(open: !isPickerOpen)
        }
    }

    private func setPicker(open: Bool) {
        DSHaptics.shared.play(.tap)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { isPickerOpen = open }
    }

    private func choose(_ period: SwipePeriod) {
        guard period.isAvailable else {
            offerPremium(.period, subject: .period(period, remaining: viewModel.catalog?.stats(for: period)?.remaining ?? 0))
            return
        }
        DSHaptics.shared.play(.deal)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { isPickerOpen = false }
        // Let the panel fold away before the new pile is dealt.
        Task {
            try? await Task.sleep(for: .milliseconds(160))
            viewModel.select(period)
        }
    }

    /// Folds the period panel away (if open), then shows the paywall.
    private func offerPremium(_ source: PaywallSource, subject: PaywallSubject) {
        DSHaptics.shared.play(.tap)
        let request = PaywallRequest(source: source, subject: subject)
        guard isPickerOpen else {
            paywall = request
            return
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { isPickerOpen = false }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            paywall = request
        }
    }

    private var periodPicker: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                if isPickerOpen {
                    Rectangle()
                        .fill(DS.Palette.scrim)
                        .ignoresSafeArea()
                        .onTapGesture { setPicker(open: false) }
                        .transition(.opacity)
                        .accessibilityLabel("Close")
                        .accessibilityAddTraits(.isButton)

                    SwipePeriodPanel(
                        selection: viewModel.period,
                        catalog: viewModel.catalog,
                        quota: viewModel.quota,
                        isPremium: premium.isPremium,
                        maxHeight: geo.size.height * 0.78,
                        thumbnail: { asset, size in
                            await viewModel.thumbnail(for: asset, targetSize: size, contentMode: .aspectFill)
                        },
                        onSelect: choose
                    )
                    .task { await viewModel.refreshCatalog() }
                    .padding(.horizontal, DS.Spacing.s)
                    .padding(.top, DS.Spacing.xs)
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.86, anchor: .top).combined(with: .opacity).combined(with: .offset(y: -16)),
                            removal: .scale(scale: 0.92, anchor: .top).combined(with: .opacity)
                        )
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func openCompress() { openCompress(fromQueue: false) }

    private func openCompress(fromQueue: Bool) {
        // Back to the run that's still going.
        if compressModel?.isBusy != true {
            guard !viewModel.compressQueue.isEmpty else { return }
            compressModel = viewModel.makeCompressModel()
        }
        if fromQueue { showsCompressFromQueue = true } else { showsCompress = true }
    }

    @ViewBuilder
    private var compressScreen: some View {
        if let compressModel {
            PhotoCompressFlowScreen(viewModel: compressModel)
        }
    }

    @ViewBuilder
    private var sessionActions: some View {
        // Compression lives with the trash now: one place for everything the swipes marked.
        if viewModel.tour == nil, viewModel.hasProgress {
            DSMenuDivider()
            resetButton
        }
    }

    private var resetButton: some View {
        Button(role: .destructive) {
            DSHaptics.shared.play(.tap)
            confirmsReset = true
        } label: {
            DSMenuLabel(title: String(localized: "Start over"), glyph: .restart, swatch: .delete)
        }
    }

    // MARK: Try-out

    /// The marked photos wait for their check: shown until they're deleted.
    private var showsTourReview: Bool {
        tour != nil && !viewModel.hasMoreCards && viewModel.hasLoaded && !isTourCleaned && !tourReviewPhotos.isEmpty
    }

    /// Fixed once the review opens, so unticking a photo doesn't take it off the grid.
    private var tourReviewPhotos: [PHAsset] { tourMarked ?? viewModel.deletionQueue }

    /// The try-out's cards are swiped (or the library ran out first): straight to the marked
    /// photos, or to the summary when nothing was marked or it's all deleted.
    private func tourFinish(_ tour: OnboardingTour) -> some View {
        ZStack {
            if showsTourReview {
                OnboardingTourReview(
                    photos: tourReviewPhotos,
                    selected: Set(viewModel.deletionQueue.map(\.localIdentifier)),
                    bytes: viewModel.deletionQueueBytes,
                    isDeleting: viewModel.isCleaning,
                    onToggle: { asset in
                        if viewModel.deletionQueue.contains(where: { $0.localIdentifier == asset.localIdentifier }) {
                            viewModel.keepFromQueue(asset)
                        } else {
                            viewModel.requeueForDeletion(asset)
                        }
                    },
                    onDelete: { Task { await cleanTour() } },
                    onContinue: finishTour
                )
                .onAppear { if tourMarked == nil { tourMarked = viewModel.deletionQueue } }
                .transition(.opacity)
            } else {
                SwipeTourFinish(
                    mode: .swipePhotos,
                    swiped: viewModel.tour?.used ?? 0,
                    media: .photos,
                    // After a cleanup onboarding goes on by itself; photos to compress wait in «Свайп фото».
                    hasQueue: !isTourCleaned && !viewModel.compressQueue.isEmpty,
                    freed: freedBytes,
                    onContinue: finishTour
                ) {
                    if !isTourCleaned { queueActions }
                }
                .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
        }
        .animation(DS.Motion.standard, value: showsTourReview)
    }

    /// Deletes the ticked photos (one system prompt), lets «Место свободно!» land, then onboarding goes on.
    private func cleanTour() async {
        let bytes = viewModel.deletionQueueBytes
        await viewModel.cleanTrash()
        // Still queued: the system prompt was declined, the grid stays up.
        guard viewModel.deletionQueue.isEmpty else { return }
        DSHaptics.shared.play(.delete)
        withAnimation(DS.Motion.standard) {
            freedBytes += bytes
            isTourCleaned = true
        }
        try? await Task.sleep(for: .seconds(1.6))
        finishTour()
    }

    /// Once only: «Продолжить» may be tapped while the cleanup's own hand-over is on its way.
    private func finishTour() {
        guard !isTourOver else { return }
        isTourOver = true
        tour?.onFinish()
    }

    /// Deletes the queue (one system prompt) and remembers how much it freed.
    private func clean() async {
        let count = viewModel.deletionQueue.count
        let bytes = viewModel.deletionQueueBytes
        await viewModel.cleanTrash()
        guard viewModel.deletionQueue.isEmpty, bytes > 0 else { return }
        DSHaptics.shared.play(.delete)
        withAnimation(DS.Motion.standard) { freedBytes += bytes }
        // The prize waits: «Удалено» opens, with «Открыть подарок» in place of «Продолжить».
        if compressGift.isReady {
            cleanup = CleanupResult(count: count, bytes: bytes)
            return
        }
        // Deleted photos don't vanish: say where they went, one tap from the album.
        viewModel.toast = DSToastMessage(
            symbol: "trash.fill",
            text: String(localized: "Photos are in Recently Deleted"),
            swatch: .grape,
            action: .init(title: String(localized: "Open")) {
                if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
            }
        )
    }

    // MARK: Done

    /// The period has no photos left (today's portion still has room).
    private var doneView: some View {
        let hasQueue = !viewModel.deletionQueue.isEmpty || !viewModel.compressQueue.isEmpty
        // Nothing to deal because there were never any photos — not because all were sorted.
        let isEmpty = viewModel.assets.isEmpty && viewModel.catalog?.stats(for: viewModel.period)?.isDone != true
        let next = viewModel.nextPreview.flatMap { $0.period == viewModel.period ? nil : $0 }

        return VStack(spacing: DS.Spacing.xl) {
            Spacer()

            ModeIllustration(mode: .swipePhotos, size: next == nil ? 150 : 104)
                .padding(next == nil ? DS.Spacing.xl : DS.Spacing.l)
                .dsTile(.ocean, radius: DS.Radius.xl)

            VStack(spacing: DS.Spacing.xs) {
                Text(hasQueue ? "Done" : isEmpty ? "Nothing here" : "All clean")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(hasQueue ? doneSummary : isEmpty ? emptyMessage : viewModel.period.finishedMessage)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            if let next {
                SwipeNextPeriodCard(
                    preview: next,
                    thumbnail: { asset, size in
                        await viewModel.thumbnail(for: asset, targetSize: size, contentMode: .aspectFill)
                    },
                    action: { choose(next.period) }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            queueActions

            if hasQueue || next != nil {
                Button(action: { setPicker(open: true) }) { pickAnotherLabel }
                    .buttonStyle(.dsSecondary)
            } else {
                Button(action: { setPicker(open: true) }) { pickAnotherLabel }
                    .buttonStyle(.dsPrimary)
            }

            if viewModel.hasProgress {
                SwipeResetLink { confirmsReset = true }
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
        .animation(DS.Motion.standard, value: next)
        // Counts change as queues are cleaned or kept photos come back.
        .task(id: "\(viewModel.period.title)-\(viewModel.keptCount)-\(viewModel.deletionQueue.count)-\(viewModel.compressQueue.count)") {
            await viewModel.loadNextPreview()
        }
    }

    private var emptyMessage: String {
        switch viewModel.period {
        case .screenshots: String(localized: "There are no screenshots in your library")
        case .oldScreenshots: String(localized: "There are no screenshots older than a week")
        default: String(localized: "No photos to sort for this period")
        }
    }

    private var pickAnotherLabel: some View {
        Label("Choose Another Period", systemImage: "calendar")
    }

    // MARK: Today's done

    /// Today's portion is swiped. One step at a time, each with one main button:
    /// 1. what the swipes marked — delete it (the gift rides on the button), compression a link;
    /// 2. the gift, when nothing is left to delete first (after a cleanup «Удалено» opens it);
    /// 3. until tomorrow — the countdown, the streak, and Premium (free) or «Продолжить» (Premium).
    private var dailyDoneView: some View {
        ZStack {
            switch dailyStep {
            case .marked: markedStep.transition(.dailyStep)
            case .gift: compressGiftStep.transition(.dailyStep)
            case .tomorrow: untilTomorrowStep.transition(.dailyStep)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
        .animation(.spring(response: 0.5, dampingFraction: 0.86), value: dailyStep)
    }

    private enum DailyStep { case marked, gift, tomorrow }

    private var dailyStep: DailyStep {
        if !viewModel.deletionQueue.isEmpty { return .marked }
        if compressGift.isReady { return .gift }
        if !viewModel.compressQueue.isEmpty { return .marked }
        return .tomorrow
    }

    /// Step 1: the marked photos as thumbnails (a tap opens the queue) and one button.
    private var markedStep: some View {
        let quota = viewModel.quota
        let count = viewModel.deletionQueue.count
        let compressCount = viewModel.compressQueue.count

        return VStack(spacing: DS.Spacing.xl) {
            Spacer()

            VStack(spacing: DS.Spacing.xs) {
                Text(quota.isPremium ? "Goal reached!" : "That's all for today!")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("\(quota.used) photos sorted")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .monospacedDigit()
            }
            .multilineTextAlignment(.center)

            VStack(spacing: DS.Spacing.s) {
                Button {
                    DSHaptics.shared.play(.tap)
                    showsTrash = true
                } label: {
                    QueueThumbStrip(
                        assets: count > 0 ? viewModel.deletionQueue : viewModel.compressQueue.map(\.asset),
                        thumbnail: { asset, size in
                            await viewModel.thumbnail(for: asset, targetSize: size, contentMode: .aspectFill)
                        },
                        side: 64,
                        maxShown: 5
                    )
                    .padding(.vertical, DS.Spacing.xs)
                    .contentShape(Rectangle())
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
                .disabled(viewModel.isCleaning)
                .accessibilityLabel("Review")

                // The button says what and how much; this says the photos can be checked first.
                Text("Tap a photo to review")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
            }

            Spacer()

            VStack(spacing: DS.Spacing.xs) {
                if count > 0 {
                    deleteWithGiftButton(count: count)
                    if compressCount > 0 { compressLink(count: compressCount) }
                } else {
                    Button(action: openCompress) {
                        HStack(spacing: DS.Spacing.xs) {
                            DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: DS.Palette.onAccent)
                            Text("Compress \(compressCount) photos")
                        }
                    }
                    .buttonStyle(DSPrimaryButtonStyle())
                    .disabled(viewModel.isCleaning)
                }
            }
        }
    }

    /// «Удалить 3 фото (61 КБ)», with «🎁 +3 сжатия» on its corner while the gift waits.
    private func deleteWithGiftButton(count: Int) -> some View {
        let bytes = viewModel.deletionQueueBytes
        return Button {
            Task { await clean() }
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                if viewModel.isCleaning {
                    ProgressView().tint(DS.Swatch.delete.onFill)
                }
                Text(bytes > 0 ? "Delete \(count) photos (\(DS.Format.bytes(bytes)))" : "Delete \(count) photos")
                    .contentTransition(.numericText())
            }
        }
        .buttonStyle(.dsDestructive)
        .disabled(viewModel.isCleaning)
        .overlay(alignment: .topTrailing) {
            if compressGift.isReady {
                giftBadge
                    .offset(x: -DS.Spacing.s, y: -12)
                    .allowsHitTesting(false)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .accessibilityHint(compressGift.isReady ? Text("\(CompressGift.size) free compressions inside") : Text(verbatim: ""))
    }

    private var giftBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "gift.fill")
                .font(.system(size: 11, weight: .bold))
            Text("+\(CompressGift.size) compressions")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(DS.Swatch.gold.onFill)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(DS.Swatch.gold.fill))
        // A ring in the screen's color cuts it out of the button.
        .overlay(Capsule().strokeBorder(DS.Palette.background, lineWidth: 2.5))
        .accessibilityHidden(true)
    }

    /// The quiet second way on: «Сжать 1 фото».
    private func compressLink(count: Int) -> some View {
        Button(action: openCompress) {
            HStack(spacing: 6) {
                DSGlyphView(glyph: .squeeze, size: 16, weight: 0.12, color: DS.Palette.textSecondary)
                Text("Compress \(count) photos")
                    .contentTransition(.numericText())
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(DS.Palette.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        .disabled(viewModel.isCleaning)
    }

    /// Step 2 without a cleanup: nothing was marked, so the gift opens right here.
    private var compressGiftStep: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            wigglingGiftBox

            VStack(spacing: DS.Spacing.xs) {
                Text("A gift for your cleanup")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("\(CompressGift.size) free compressions inside")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)

            Spacer()

            VStack(spacing: DS.Spacing.xs) {
                Button(action: openCompressGift) {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "gift.fill")
                            .font(.system(size: 17, weight: .bold))
                        Text("Open the Gift")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: .gold))

                if !viewModel.compressQueue.isEmpty {
                    compressLink(count: viewModel.compressQueue.count)
                }
            }
        }
    }

    /// Step 3: when the next swipes come, the streak, and the one way past the wait.
    private var untilTomorrowStep: some View {
        let quota = viewModel.quota

        return VStack(spacing: DS.Spacing.xl) {
            Spacer()

            if quota.isPremium {
                VStack(spacing: DS.Spacing.xs) {
                    Text("Goal reached!")
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("\(quota.used) photos sorted")
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .monospacedDigit()
                    if quota.streak > 0 {
                        SwipeStreakChip(days: quota.streak)
                            .padding(.top, DS.Spacing.xs)
                    }
                }
                .multilineTextAlignment(.center)
            } else {
                VStack(spacing: DS.Spacing.xxs) {
                    Text("\(quota.nextLimit) new swipes in")
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(Self.timeLeft(until: quota.renewsAt, from: context.date))
                            .font(.system(size: 52, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textPrimary)
                            .contentTransition(.numericText(countsDown: true))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .multilineTextAlignment(.center)

                SwipeStreakLadder(today: quota.streakDay)
            }

            Spacer()

            VStack(spacing: DS.Spacing.xs) {
                if quota.isPremium {
                    Button(action: continuePastGoal) { continueLabel }
                        .buttonStyle(.dsPrimary)
                } else {
                    // The free day is over: the one moment Premium is the natural next step.
                    Button {
                        let left = viewModel.remainingAssets
                        offerPremium(.dailyDone, subject: PaywallSubject(
                            ids: left.lazy.map(\.localIdentifier), count: viewModel.catalog?.all.remaining ?? left.count
                        ))
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            DSGlyphView(glyph: .gem, size: 20, weight: 0.1, color: DS.Swatch.gold.onFill)
                            Text("Swipe Without Limits")
                        }
                    }
                    .buttonStyle(DSPrimaryButtonStyle(swatch: .gold))
                }

                Button {
                    DSHaptics.shared.play(.tap)
                    goHome()
                } label: {
                    Text("Home")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
            }
        }
    }

    /// «8 ч 29 мин» in the user's language.
    private static func timeLeft(until date: Date, from now: Date) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropLeading
        let seconds = max(60, date.timeIntervalSince(now))
        return formatter.string(from: seconds) ?? DS.Format.countdown(to: date, from: now)
    }

    // MARK: Gift

    /// Free, out of swipes, and today's gift still closed: open it right here.
    private var giftWaitingView: some View {
        let gift = viewModel.quota.pendingGift
        return VStack(spacing: DS.Spacing.xl) {
            Spacer()

            wigglingGiftBox

            VStack(spacing: DS.Spacing.xs) {
                Text("A gift is waiting")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(gift.map { String(localized: "\($0.daily) swipes for today inside") } ?? String(localized: "Today's swipes are inside"))
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            Button(action: openGift) {
                Text("Open the Gift")
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: SwipeGiftCard.swatch))

            queueActions
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    /// A box that bobs and, every few seconds, wiggles to be opened.
    private var wigglingGiftBox: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let cycle = t.truncatingRemainder(dividingBy: 2.8)
            let wiggle = cycle < 0.6 ? sin(cycle * 30) * 8 * (1 - cycle / 0.6) : 0
            GiftBox(size: 170)
                .rotationEffect(.degrees(wiggle), anchor: .bottom)
                .offset(y: sin(t * 2) * 5)
        }
        .frame(height: 200)
    }

    private func openGift() {
        guard let gift = viewModel.quota.collectGift() else { return }
        withAnimation(.easeOut(duration: 0.25)) { openedGift = gift }
        SwipeGiftNotifier.rescheduleSoon()
    }

    private func openCompressGift() {
        guard compressGift.open() != nil else { return }
        DSHaptics.shared.play(.tap)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { showsCompressGift = true }
    }

    private func closeGift(startsSwiping: Bool) {
        HomeAnalytics.giftClosed(startsSwiping: startsSwiping, place: .swipe)
        withAnimation(.easeOut(duration: 0.3)) { openedGift = nil }
    }

    private var continueLabel: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text("Continue")
            Image(systemName: "arrow.right")
        }
    }

    private var resetSummary: SwipeResetSummary {
        SwipeResetSummary(
            kept: viewModel.keptCount,
            delete: viewModel.deletionQueue.count,
            compress: viewModel.compressQueue.count,
            swiped: viewModel.history.count
        )
    }

    /// Lets the sheet slide away, then deals the whole period again.
    private func reset() {
        isPickerOpen = false
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            DSHaptics.shared.play(.deal)
            viewModel.resetProgress()
            viewModel.toast = DSToastMessage(symbol: "arrow.counterclockwise", text: String(localized: "Starting over"), swatch: .ocean)
            await viewModel.refreshCatalog()
        }
    }

    private func continuePastGoal() {
        DSHaptics.shared.play(.deal)
        withAnimation(DS.Motion.standard) { viewModel.quota.continuePastGoal() }
    }

    /// Compress / delete / review buttons for whatever the swipes queued.
    @ViewBuilder
    private var queueActions: some View {
        let count = viewModel.deletionQueue.count
        let compressCount = viewModel.compressQueue.count
        if count > 0 || compressCount > 0 {
            VStack(spacing: DS.Spacing.s) {
                if compressCount > 0 {
                    Button(action: openCompress) {
                        HStack(spacing: DS.Spacing.xs) {
                            DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: DS.Palette.onAccent)
                            Text("Compress \(compressCount) photos")
                                .contentTransition(.numericText())
                        }
                    }
                    .buttonStyle(DSPrimaryButtonStyle())
                    .disabled(viewModel.isCleaning)
                }

                if count > 0 {
                    Button {
                        Task { await clean() }
                    } label: {
                        // What it frees rides along in the button: «Удалить 11 фото (28 МБ)».
                        let bytes = viewModel.deletionQueueBytes
                        Text(bytes > 0 ? "Delete \(count) photos (\(DS.Format.bytes(bytes)))" : "Delete \(count) photos")
                            .contentTransition(.numericText())
                    }
                    .buttonStyle(.dsDestructive)
                    .disabled(viewModel.isCleaning)

                    NavigationLink("Review") {
                        DeletionQueueView(viewModel: viewModel)
                    }
                    .buttonStyle(.dsSecondary)
                }
            }
        }
    }
}

private extension AnyTransition {
    /// One step of «На сегодня всё!» handing over to the next.
    static var dailyStep: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 24)),
            removal: .opacity.combined(with: .scale(scale: 0.96))
        )
    }
}

private extension PhotoSwipeScreen {
    var doneSummary: String {
        var parts: [String] = []
        if !viewModel.deletionQueue.isEmpty {
            parts.append(String(localized: "delete \(viewModel.deletionQueue.count) · \(viewModel.spaceToBeFreedFormatted)"))
        }
        if !viewModel.compressQueue.isEmpty {
            parts.append(String(localized: "compress \(viewModel.compressQueue.count)"))
        }
        return String(localized: "Photos: \(parts.joined(separator: " · "))")
    }
}

// MARK: - Helpers

private struct AssetItem: Identifiable, SwipeVaultHideable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
    var vaultAsset: PHAsset { asset }
}

/// What a cleanup removed, for the «Удалено» screen it opens.
private struct CleanupResult: Hashable {
    let id = UUID()
    let count: Int
    let bytes: Int64
}

// MARK: - Preview deck (no PhotoKit)

struct PreviewDeckHost: View {
    let period: SwipePeriod
    let queued: Int

    init(period: SwipePeriod = .all, queued: Int = 4) {
        self.period = period
        self.queued = queued
    }

    @State private var index = 0
    @State private var history: [SwipeDirection] = []

    private struct PreviewItem: Identifiable {
        let id: Int
        let image: String
    }

    private let items = ["story-fjord", "story-canoe", "story-hiker", "story-sea"]
        .enumerated().map { PreviewItem(id: $0.offset, image: $0.element) }

    var body: some View {
        SwipeDeck(
            items: Array(items[min(index, items.count)...]),
            load: { item, _ in
                guard let image = UIImage(named: item.image) else { return nil }
                return SwipeCardContent(image: image, title: "Dec 15", subtitle: "3.4 MB", isFavorite: item.id == 1)
            },
            onSwipe: { _, direction in
                history.append(direction)
                index += 1
            },
            canUndo: !history.isEmpty,
            onUndo: {
                guard let last = history.popLast() else { return nil }
                index -= 1
                return last
            },
            trashButton: SwipeTrashButton(count: queued + history.filter { $0 == .left }.count, size: "12 MB", compressCount: 3, open: {})
        ) { _, _ in
            Button {} label: { DSMenuLabel(title: "Share", glyph: .share) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SwipeDailyProgress(
                fraction: Double(22 + index) / 150,
                note: "\(128 - index) more",
                gift: .locked
            )
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                SwipePeriodButton(period: period, quota: .photos, position: 22 + index, isOpen: false) {}
            }
        }
    }
}

#Preview {
    NavigationStack { PhotoSwipeScreen() }
}

// MARK: - Queue thumbnails

/// The photos queued for deletion as a row of small squares, so «Удалить» shows what it takes.
/// Whatever doesn't fit collapses into a «+N» square.
private struct QueueThumbStrip: View {
    let assets: [PHAsset]
    let thumbnail: (PHAsset, CGSize) async -> UIImage?

    var side: CGFloat = 40
    var maxShown = 7
    private var spacing: CGFloat { side > 50 ? 8 : 6 }

    var body: some View {
        let shown = assets.count > maxShown ? Array(assets.prefix(maxShown - 1)) : assets
        let more = assets.count - shown.count
        HStack(spacing: spacing) {
            ForEach(shown, id: \.localIdentifier) { asset in
                QueueThumb(asset: asset, side: side, thumbnail: thumbnail)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            if more > 0 {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .fill(DS.Palette.surfaceMuted)
                    .frame(width: side, height: side)
                    .overlay {
                        Text("+\(more)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
            }
        }
        .animation(DS.Motion.standard, value: assets.map(\.localIdentifier))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(assets.count) photos to delete")
        .accessibilityHint("Opens the review")
    }
}

private struct QueueThumb: View {
    let asset: PHAsset
    let side: CGFloat
    let thumbnail: (PHAsset, CGSize) async -> UIImage?

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
        Color.clear
            .frame(width: side, height: side)
            .background(DS.Palette.surfaceMuted)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: 1) }
            .task(id: asset.localIdentifier) {
                let pixels = side * displayScale
                let loaded = await thumbnail(asset, CGSize(width: pixels, height: pixels))
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}
