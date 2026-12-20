import SwiftUI
import Photos
import UIKit

/// "Свайп фото": swipe left to queue for deletion, right to keep,
/// up to keep and put it in an album (picked in a sheet), down to queue for compression.
/// Cards can also be shared.
///
/// Opened from onboarding with a `tour`, it deals only `OnboardingTour.cardCount` cards,
/// then offers the usual cleanup and «Продолжить» on with onboarding; once the cleanup
/// is done, onboarding goes on by itself.
struct PhotoSwipeScreen: View {
    @StateObject private var viewModel: PhotoViewModel
    /// Kept from the first init, so the try-out doesn't vanish mid-way.
    @State private var tour: OnboardingTour?
    /// Space freed by «Удалить» on this screen.
    @State private var freedBytes: Int64 = 0
    /// «В альбом»: the sheet a swipe up opens.
    @State private var albumPicker = AlbumPicker()
    @State private var compressModel: PhotoCompressViewModel?
    @State private var showsCompress = false
    /// The compress flow pushed over the queue screen rather than over the deck.
    @State private var showsCompressFromQueue = false
    private var isCompressShown: Bool { showsCompress || showsCompressFromQueue }
    @State private var showsTrash = false
    @State private var isPickerOpen = false
    @State private var paywall: PaywallSource?
    @State private var premium = PremiumAccess.shared
    @State private var confirmsReset = false
    /// Today's gift, being opened over the screen.
    @State private var openedGift: SwipeGift?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase

    init(tour: OnboardingTour? = nil) {
        _viewModel = StateObject(wrappedValue: PhotoViewModel(tourLimit: tour == nil ? nil : OnboardingTour.cardCount))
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
                    if viewModel.hasMoreCards {
                        ToolbarItem(placement: .principal) {
                            SwipeCountHeader(position: count.position, total: count.limit, done: count.used, swatch: .ocean, accessibilityPrefix: String(localized: "Photo "))
                        }
                    }
                } else {
                    ToolbarItem(placement: .principal) { periodButton }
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
        .fullScreenCover(item: $paywall) { source in
            PaywallView(source: source, unsortedCount: viewModel.catalog?.all.remaining)
        }
        .overlay {
            if let openedGift {
                SwipeGiftReveal(gift: openedGift, onStart: closeGift, onClose: closeGift)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .toolbar(openedGift == nil ? .automatic : .hidden, for: .navigationBar)
        .sheet(isPresented: $confirmsReset) {
            SwipeResetSheet(summary: resetSummary, media: .photos, swatch: .ocean, onConfirm: reset)
        }
        // The free portion just ran out: let the celebration land, then offer Premium.
        .onChange(of: viewModel.quota.isExhausted) { wasExhausted, isExhausted in
            // The try-out ends on its own summary — no paywall on the way.
            guard !wasExhausted, isExhausted, tour == nil else { return }
            PaywallAnalytics.limitReached(viewModel.quota)
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                guard viewModel.quota.isExhausted, paywall == nil, !isPickerOpen else { return }
                paywall = .dailyLimit
            }
        }
        .swipeGuide(.photos, isEligible: !isRunningInPreviews && viewModel.authorization.isGranted && viewModel.hasMoreCards)
        .albumPicker(albumPicker)
        .task {
            guard !isRunningInPreviews else { return }
            await viewModel.onAppear()
            // Albums ready before the first swipe up: the sheet opens with them in place.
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
                    confirm: albumPicker.swipeConfirm { $0.asset },
                    trashButton: SwipeTrashButton(
                        count: viewModel.deletionQueue.count,
                        size: viewModel.spaceToBeFreedFormatted,
                        compressCount: viewModel.compressQueue.count,
                        open: { showsTrash = true }
                    )
                ) { item, content in
                    SwipeCardActions(asset: item.asset, preview: content?.image)
                    sessionActions
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if viewModel.tour == nil { SwipeDailyProgress(fraction: viewModel.quota.progress) }
                }
                // A new period deals a fresh pile.
                .id(viewModel.period)
                .transition(.opacity)
            } else if viewModel.isLoading || (tour != nil && !viewModel.hasLoaded) {
                ProgressView()
            } else if let tour {
                tourFinish(tour)
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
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
            offerPremium(.period)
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
    private func offerPremium(_ source: PaywallSource) {
        DSHaptics.shared.play(.tap)
        guard isPickerOpen else {
            paywall = source
            return
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { isPickerOpen = false }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            paywall = source
        }
    }

    private var periodPicker: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                if isPickerOpen {
                    Rectangle()
                        .fill(DS.Palette.scrim)
                        .ignoresSafeArea(edges: .bottom)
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

    /// The try-out's cards are swiped (or the library ran out first).
    private func tourFinish(_ tour: OnboardingTour) -> some View {
        SwipeTourFinish(
            mode: .swipePhotos,
            swiped: viewModel.tour?.used ?? 0,
            media: .photos,
            hasQueue: !viewModel.deletionQueue.isEmpty || !viewModel.compressQueue.isEmpty,
            pending: viewModel.deletionQueueBytes,
            freed: freedBytes,
            onContinue: tour.onFinish
        ) {
            VStack(spacing: DS.Spacing.m) {
                queueActions
                if !viewModel.deletionQueue.isEmpty {
                    // The thumbnails are a way into the same check as «Проверить».
                    NavigationLink {
                        DeletionQueueView(viewModel: viewModel)
                    } label: {
                        QueueThumbStrip(assets: viewModel.deletionQueue) { asset, size in
                            await viewModel.thumbnail(for: asset, targetSize: size, contentMode: .aspectFill)
                        }
                        .padding(.vertical, DS.Spacing.xs)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
                    .simultaneousGesture(TapGesture().onEnded { DSHaptics.shared.play(.tap) })
                    .disabled(viewModel.isCleaning)
                }
            }
        }
    }

    /// Deletes the queue (one system prompt) and remembers how much it freed.
    private func clean() async {
        let bytes = viewModel.deletionQueueBytes
        await viewModel.cleanTrash()
        guard viewModel.deletionQueue.isEmpty, bytes > 0 else { return }
        DSHaptics.shared.play(.delete)
        withAnimation(DS.Motion.standard) { freedBytes += bytes }
        if let tour {
            // The try-out's cleanup is done: let «Место свободно!» land, then onboarding goes on.
            guard viewModel.compressQueue.isEmpty else { return }
            try? await Task.sleep(for: .seconds(1.6))
            tour.onFinish()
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
                Text(hasQueue ? doneSummary : isEmpty ? String(localized: "No photos to sort for this period") : viewModel.period.finishedMessage)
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

    private var pickAnotherLabel: some View {
        Label("Choose Another Period", systemImage: "calendar")
    }

    /// Today's portion is swiped: celebrate, then either count down to the next one and
    /// offer Premium (free), or let Premium keep going.
    private var dailyDoneView: some View {
        let quota = viewModel.quota
        let hasQueue = !viewModel.deletionQueue.isEmpty || !viewModel.compressQueue.isEmpty

        return VStack(spacing: DS.Spacing.xl) {
            Spacer()

            DSProgressRing(progress: 1, swatch: .keep, lineWidth: 16) {
                VStack(spacing: 0) {
                    Text("\(quota.used)")
                        .font(.system(size: 48, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("photos today")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            .frame(width: 190, height: 190)

            VStack(spacing: DS.Spacing.xs) {
                Text(quota.isPremium ? "Goal reached!" : "That's all for today!")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Group {
                    if quota.isPremium {
                        Text("Keep going or come back tomorrow")
                    } else {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text("Tomorrow's gift: \(quota.nextLimit) swipes \(DS.Format.countdown(to: quota.renewsAt, from: context.date))")
                        }
                    }
                }
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)

                if quota.isPremium {
                    if quota.streak > 0 {
                        SwipeStreakChip(days: quota.streak)
                            .padding(.top, DS.Spacing.xs)
                    }
                } else {
                    SwipeStreakLadder(today: quota.streakDay)
                        .padding(.top, DS.Spacing.m)
                }
            }

            Spacer()

            if !quota.isPremium {
                PremiumUpsellCard { offerPremium(.dailyDone) }
            }

            queueActions

            if quota.isPremium {
                if hasQueue {
                    Button(action: continuePastGoal) { continueLabel }
                        .buttonStyle(.dsSecondary)
                } else {
                    Button(action: continuePastGoal) { continueLabel }
                        .buttonStyle(.dsPrimary)
                }
            }

            if viewModel.canUndo {
                Button {
                    DSHaptics.shared.play(.undo)
                    withAnimation(DS.Motion.standard) { _ = viewModel.undo() }
                } label: {
                    Label("Undo Last Photo", systemImage: "arrow.uturn.backward")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.l)
    }

    // MARK: Gift

    /// Free, out of swipes, and today's gift still closed: open it right here.
    private var giftWaitingView: some View {
        let gift = viewModel.quota.pendingGift
        return VStack(spacing: DS.Spacing.xl) {
            Spacer()

            ZStack {
                TimelineView(.animation(minimumInterval: 1 / 60)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let cycle = t.truncatingRemainder(dividingBy: 2.8)
                    let wiggle = cycle < 0.6 ? sin(cycle * 30) * 8 * (1 - cycle / 0.6) : 0
                    GiftBox(size: 170)
                        .rotationEffect(.degrees(wiggle), anchor: .bottom)
                        .offset(y: sin(t * 2) * 5)
                }
            }
            .frame(height: 200)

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

    private func openGift() {
        guard let gift = viewModel.quota.collectGift() else { return }
        withAnimation(.easeOut(duration: 0.25)) { openedGift = gift }
        SwipeGiftNotifier.rescheduleSoon()
    }

    private func closeGift() {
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

/// Thin full-width bar under the toolbar: how far today's swipes have gone.
struct SwipeDailyProgress: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(DS.Palette.stroke)
            .frame(height: 3)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(DS.Palette.accent)
                        .frame(width: geo.size.width * fraction)
                        .animation(.snappy, value: fraction)
                }
            }
            .padding(.horizontal, DS.Spacing.l)
            .padding(.top, DS.Spacing.xs)
            .accessibilityHidden(true)
    }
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
            SwipeDailyProgress(fraction: Double(22 + index) / 150)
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

    private let side: CGFloat = 40
    private let spacing: CGFloat = 6
    private let maxShown = 7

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
