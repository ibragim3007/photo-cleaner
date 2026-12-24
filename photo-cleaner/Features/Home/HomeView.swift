import Photos
import SwiftUI

/// Home, from the loudest to the quietest: what can be freed, one suggestion,
/// the two swipe decks with the user's own shots, then a list of the other modes.
struct HomeView: View {
    let onSelect: (AppRoute) -> Void

    @State private var freedBytes = CleanupProgress.freedBytes
    /// The library estimate behind `standing` — also the «Свайп видео» tile's count.
    @State private var estimate: LibraryCleanupEstimate?
    private let junk = JunkViewModel.shared
    private let similar = SimilarViewModel.shared
    @State private var hasLibraryAccess = Self.readsLibrary
    @State private var showsSettings = false
    @State private var paywall: PaywallSource?
    @State private var premiumHook = PremiumHook.premium
    @State private var vaultLock = VaultLock.shared
    @State private var changesVaultCode = false
    @State private var confirmsVaultHide = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    private let advisor = HomeAdvisor.shared
    private let premium = PremiumAccess.shared
    private let upNext = SwipeUpNext.shared
    @State private var quota = DailySwipeQuota.photos
    /// The gift being opened full screen.
    @State private var openedGift: SwipeGift?
    @State private var isOnScreen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                header
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.grid) {
                    giftCard
                    recommendation
                    grid
                }
                .animation(DS.Motion.standard, value: advisor.isVisible)
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: quota.pendingGift)
            }
            .animation(DS.Motion.standard, value: focusesGift)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.xs)
            .padding(.bottom, DS.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .dsScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showsSettings) { SettingsScreen().backgroundJobBar() }
        .fullScreenCover(item: $paywall) { source in PaywallView(source: source) }
        .overlay {
            if let openedGift {
                SwipeGiftReveal(
                    gift: openedGift,
                    onStart: { closeGift(thenSwipe: true) },
                    onClose: { closeGift(thenSwipe: false) }
                )
                .transition(.opacity)
                .zIndex(1)
            }
        }
        // A scan finished while Home was up: its findings go on the tile.
        .onChange(of: junk.isSearching || similar.isSearching) { _, searching in
            guard !searching else { return }
            advisor.refresh()
            refreshStanding()
        }
        .onChange(of: shownPictures, initial: true) { _, pictures in HomePhotos.shared.show(pictures) }
        .sheet(isPresented: $changesVaultCode) { VaultChangeCodeSheet() }
        .sheet(isPresented: $confirmsVaultHide) { VaultHideSheet(onConfirm: hideVault) }
        .reviewPrompt(isCalm: isCalm)
        .onAppear {
            isOnScreen = true
            advisor.refresh()
            // Back from a mode, maybe after a cleanup — fresh figures in the header.
            refreshStanding()
            upNext.refresh()
            refreshPremiumHook(newVisit: true)
            HomeAnalytics.shown(gift: quota.pendingGift)
        }
        // Leaving for a mode ends a pending «Вернуть»: it shouldn't greet you on the way back.
        .onDisappear {
            isOnScreen = false
            advisor.settleSkip()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            advisor.refresh()
            refreshStanding()
            upNext.refresh()
            // A new day may have brought fresh limits — «Снять лимит» goes away.
            refreshPremiumHook(newVisit: false)
        }
    }

    /// Home is in front, with nothing over it and no gift to open: a fair moment for a question.
    private var isCalm: Bool {
        isOnScreen && scenePhase == .active
            && quota.pendingGift == nil && openedGift == nil && paywall == nil
            && !showsSettings && !changesVaultCode && !confirmsVaultHide
            && !VaultLibrary.shared.isPresented && VaultLibrary.shared.setupRequest == nil
            && BackgroundJobs.shared.reopened == nil && AlbumRouter.shared.presented == nil
    }

    // MARK: Gift

    /// Today's swipes, waiting to be opened — free users only.
    @ViewBuilder
    private var giftCard: some View {
        if let gift = quota.pendingGift {
            SwipeGiftCard(gift: gift, action: openGift)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .top)),
                    removal: .opacity.combined(with: .scale(scale: 1.08))
                ))
                .dsAppear(index: 1)
        }
    }

    private func openGift() {
        guard let gift = quota.collectGift() else { return }
        withAnimation(.easeOut(duration: 0.25)) { openedGift = gift }
        SwipeGiftNotifier.rescheduleSoon()
    }

    private func closeGift(thenSwipe: Bool) {
        HomeAnalytics.giftClosed(startsSwiping: thenSwipe, place: .home)
        withAnimation(.easeOut(duration: 0.3)) { openedGift = nil }
        guard thenSwipe else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            open(.swipePhotos, from: .gift)
        }
    }

    /// First launch with the welcome gift waiting: it's the only accent on Home.
    private var focusesGift: Bool {
        quota.pendingGift?.isWelcome == true
    }

    /// Photo swipe count — free users, once today's gift is opened.
    private var swipeBalance: ModeTile.SwipeBalance? {
        guard !premium.isPremium, quota.pendingGift == nil else { return nil }
        return ModeTile.SwipeBalance(remaining: quota.remaining, streak: quota.streak)
    }

    // MARK: Recommendation

    @ViewBuilder
    private var recommendation: some View {
        if advisor.isVisible, !focusesGift {
            RecommendationDeck(
                advisor: advisor, isFeatured: quota.pendingGift == nil, pictures: pictures(for:)
            ) { open($0.mode, period: $0.kind.period, from: .recommendation) }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
                    removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                ))
        }
    }

    /// Opening a mode — from the card or a tile — tells the advisor it was used.
    private func open(_ mode: AppMode, period: SwipePeriod? = nil, from origin: HomeAnalytics.ModeOrigin) {
        HomeAnalytics.modeOpened(mode, from: origin)
        advisor.didOpen(mode)
        onSelect(AppRoute(mode: mode, period: period))
    }

    // MARK: Header

    private var header: some View {
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: DS.Spacing.xs))

        return row {
            headline.layoutPriority(1)
            HStack(spacing: DS.Spacing.xs) {
                Spacer(minLength: 0)
                premiumCorner
                settingsButton
            }
        }
    }

    /// The figure, or a plain title when there's no library to measure.
    @ViewBuilder
    private var headline: some View {
        if hasLibraryAccess {
            Button(action: openSettings) {
                CleanupReadout(standing: standing)
                    .contentShape(Rectangle().inset(by: -DS.Spacing.xs))
            }
            .buttonStyle(DSPressableButtonStyle())
            .disabled(standing == nil)
            .accessibilityHint("Storage and app settings")
        } else {
            Text("What should we clean?")
                .dsFont(DS.Typography.title)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var settingsButton: some View {
        Button(action: openSettings) {
            DSGlyphView(glyph: .gear, size: 20, weight: 0.09, color: DS.Palette.textPrimary)
                .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityLabel("Settings")
    }

    /// Keep the gem when the full label does not fit beside the title.
    @ViewBuilder
    private var premiumCorner: some View {
        if premium.isPremium {
            ViewThatFits(in: .horizontal) {
                PremiumStatusBadge()
                PremiumStatusBadge(isCompact: true)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
        } else {
            ViewThatFits(in: .horizontal) {
                PremiumHomeButton(hook: premiumHook, action: openPaywall)
                PremiumHomeButton(hook: premiumHook, isCompact: true, action: openPaywall)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
        }
    }

    private func openPaywall() {
        DSHaptics.shared.play(.tap)
        PaywallAnalytics.homeButtonTapped(premiumHook)
        paywall = .home
    }

    /// Picks what the Premium pill says; a new visit moves the rotation on.
    private func refreshPremiumHook(newVisit: Bool) {
        DailySwipeQuota.photos.rollOverIfNeeded()
        DailySwipeQuota.videos.rollOverIfNeeded()
        DailySwipeQuota.similarGroups.rollOverIfNeeded()
        CompressCredits.shared.refresh()
        let visit = newVisit ? HomeVisits.next() : max(0, HomeVisits.current - 1)
        premiumHook = PremiumHook.current(visit: visit)
    }

    /// The library estimate is cached until the library changes, so this is cheap on a return.
    private func refreshStanding() {
        hasLibraryAccess = Self.readsLibrary
        Task {
            var measured = await LibraryMeasurements.shared.cleanupEstimate()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demoRecommendations") { measured = .demo }
            #endif
            estimate = measured
            freedBytes = CleanupProgress.freedBytes
        }
    }

    private static var readsLibrary: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    // MARK: Photos

    /// The shots a suggestion is about.
    private func pictures(for kind: HomeRecommendation.Kind) -> [HomePhotos.Picture] {
        switch kind {
        case .similar: advisor.numbers?.similarSamples.map { .asset($0) } ?? []
        case .junk: advisor.numbers?.junkSamples.map { .asset($0) } ?? []
        case .heavyVideos: estimate?.samples.videos.map(\.picture) ?? []
        case .screenshots: advisor.numbers?.digest.oldScreenshotSamples.map { .asset($0) } ?? []
        case .freshSeries: estimate?.samples.recent.map(\.picture) ?? []
        }
    }

    /// The very cards «Свайп фото» deals next.
    private var photoDeck: [HomePhotos.Picture]? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoRecommendations") {
            return estimate.map { $0.samples.recent.prefix(3).map(\.picture) }
        }
        #endif
        return upNext.hand.map { $0.ids.map { .asset($0) } }
    }

    private var videoDeck: [HomePhotos.Picture]? {
        estimate.map { $0.samples.videos.prefix(3).map(\.picture) }
    }

    /// Everything on screen now.
    private var shownPictures: [HomePhotos.Picture] {
        (photoDeck ?? []) + (videoDeck ?? []) + advisor.deck.flatMap { pictures(for: $0.kind).prefix(2) }
    }

    /// The header's figure, from the same measurements as the card and the tiles.
    private var standing: CleanupStanding? {
        guard let estimate, let numbers = advisor.numbers else { return nil }
        return CleanupStanding(
            reclaimable: numbers.reclaimable(estimate: estimate),
            freed: freedBytes,
            hasSuggestion: advisor.recommendation != nil
        )
    }

    private func openSettings() {
        DSHaptics.shared.play(.tap)
        HomeAnalytics.tapped(.settings)
        showsSettings = true
    }

    // MARK: Modes

    private var grid: some View {
        VStack(spacing: DS.Spacing.grid) {
            swipeTiles
                .dsAppear(index: 2)
            modeList
                .dsAppear(index: 3)

            if !vaultLock.isHidden {
                VaultHomeCard(
                    action: {
                        DSHaptics.shared.play(.tap)
                        HomeAnalytics.tapped(.vault)
                        VaultLibrary.shared.isPresented = true
                    },
                    onChangeCode: { changesVaultCode = true },
                    onHide: { confirmsVaultHide = true }
                )
                .dsAppear(index: 4)
                .transition(.vaultTuck)
            }

            // A game rather than a cleanup: on its own, below everything else.
            HomeModeRow(mode: .tournament) { open(.tournament, from: .tile) }
                .background(DS.Palette.surfaceMuted)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
                .dsAppear(index: 5)
        }
    }

    /// A gift, suggestion or its undo card already has the user's attention.
    private var highlightedMode: ModeTile.Highlight? {
        guard quota.pendingGift == nil, !advisor.isVisible,
              let estimate, let numbers = advisor.numbers else { return nil }

        var unavailable = Set<AppMode>()
        if quota.isExhausted { unavailable.insert(.swipePhotos) }
        if DailySwipeQuota.videos.isExhausted { unavailable.insert(.swipeVideos) }
        if similar.isSearching || DailySwipeQuota.similarGroups.isExhausted { unavailable.insert(.similarPhotos) }
        if junk.isSearching { unavailable.insert(.junkPhotos) }
        if !CompressCredits.shared.allows(1) {
            unavailable.formUnion([.compressPhotos, .compressVideos, .livePhotos])
        }
        // Nothing big to free: point at today's swipes, the card no longer repeats them.
        // «Всё чисто» in the header rules out a tile that promises space.
        if standing?.isClean == false, let best = numbers.bestCleanupMode(estimate: estimate, excluding: unavailable) {
            return ModeTile.Highlight(mode: best.mode, bytes: best.bytes)
        }
        return unavailable.contains(.swipePhotos) ? nil : ModeTile.Highlight(mode: .swipePhotos, bytes: nil)
    }

    private var swipeTiles: some View {
        let highlighted = highlightedMode
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: DS.Spacing.grid))
            : AnyLayout(HStackLayout(spacing: DS.Spacing.grid))
        return row {
            ModeTile(
                mode: .swipePhotos, pictures: photoDeck,
                figure: premium.isPremium ? .unlimited : nil, swipeBalance: swipeBalance,
                highlight: highlighted?.mode == .swipePhotos ? highlighted : nil
            ) { open(.swipePhotos, from: .tile) }
            ModeTile(
                mode: .swipeVideos, pictures: videoDeck, figure: videoFigure,
                highlight: highlighted?.mode == .swipeVideos ? highlighted : nil
            ) { open(.swipeVideos, from: .tile) }
        }
        .fixedSize(horizontal: false, vertical: true)
        // Room above for the «Начните здесь» tab on a tile's top edge.
        .padding(.top, highlighted.map { [.swipePhotos, .swipeVideos].contains($0.mode) } == true ? DS.Spacing.xs : 0)
    }

    private var modeList: some View {
        let highlighted = highlightedMode
        let rows: [(mode: AppMode, figure: ModeTile.Figure?)] = [
            (.similarPhotos, similarFigure),
            (.junkPhotos, junkFigure),
            (.compressVideos, compressVideoFigure),
            (.compressPhotos, nil),
            (.livePhotos, liveFigure)
        ]
        return VStack(spacing: 0) {
            ForEach(rows, id: \.mode) { row in
                HomeModeRow(
                    mode: row.mode, figure: row.figure,
                    highlight: highlighted?.mode == row.mode ? highlighted : nil
                ) { open(row.mode, from: .tile) }
            }
        }
        .background(DS.Palette.surfaceMuted)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
    }

    // MARK: Vault

    /// «Скрыть» in the sheet: the sheet goes down first, so the tile is seen folding away.
    private func hideVault() {
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            DSHaptics.shared.play(.save)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { vaultLock.hide() }
            VaultLibrary.shared.toast = DSToastMessage(
                symbol: "eye.slash.fill",
                text: String(localized: "Vault hidden"),
                swatch: .vault,
                // A change of mind right away needs no code — it was you a second ago.
                action: .init(title: String(localized: "Undo")) {
                    DSHaptics.shared.play(.undo)
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { VaultLock.shared.reveal() }
                },
                key: "vault.visibility"
            )
        }
    }

    // MARK: Tile figures

    /// Every video in the library: «7 видео · 403 МБ».
    private var videoFigure: ModeTile.Figure? {
        guard hasLibraryAccess else { return nil }
        guard let videos = estimate?.videos else { return .loading }
        guard videos.count > 0 else { return .clean(String(localized: "No videos")) }
        return .found(count: String(localized: "\(videos.count) videos"), bytes: videos.bytes)
    }

    /// The last junk scan: «312 фото · 1,1 ГБ».
    private var junkFigure: ModeTile.Figure {
        if junk.isSearching { return .searching }
        guard let numbers = advisor.numbers else { return .loading }
        guard numbers.junkScanned else { return .unchecked }
        guard numbers.junkCount > 0 else { return .clean(String(localized: "No junk")) }
        return .found(count: String(localized: "\(numbers.junkCount) photos"), bytes: numbers.junkBytes)
    }

    /// What compressing the library's videos would save; no figure when there's little to win.
    private var compressVideoFigure: ModeTile.Figure? {
        guard let videos = estimate?.compressibleVideos else { return .loading }
        guard videos.bytes > 0 else { return nil }
        return .found(count: String(localized: "\(videos.count) videos"), bytes: videos.bytes)
    }

    /// Every Live Photo and the space its video takes.
    private var liveFigure: ModeTile.Figure? {
        guard hasLibraryAccess else { return nil }
        guard let photos = estimate?.allLivePhotos else { return .loading }
        guard photos.bytes > 0 else { return .clean(String(localized: "No Live Photos")) }
        return .found(count: String(localized: "\(photos.count) Live Photos"), bytes: photos.bytes)
    }

    /// The last similar scan: «46 групп · 1,4 ГБ» — what deleting all but the best frees.
    private var similarFigure: ModeTile.Figure {
        if similar.isSearching { return .searching }
        guard let numbers = advisor.numbers else { return .loading }
        guard numbers.similarScanned else { return .unchecked }
        guard numbers.similarGroups > 0 else { return .clean(String(localized: "No similar photos")) }
        return .found(count: String(localized: "\(numbers.similarGroups) groups"), bytes: numbers.similarBytes)
    }
}

#Preview("Home — Light") {
    NavigationStack { HomeView { _ in } }
        .preferredColorScheme(.light)
}

#Preview("Home — Dark") {
    NavigationStack { HomeView { _ in } }
        .preferredColorScheme(.dark)
}
