import SwiftUI

/// Main menu: a bento grid of cleaning modes.
struct HomeView: View {
    let onSelect: (AppMode) -> Void

    @State private var standing: CleanupStanding?
    /// The library estimate behind `standing` — also the «Свайп видео» tile's count.
    @State private var estimate: LibraryCleanupEstimate?
    private let junk = JunkViewModel.shared
    private let similar = SimilarViewModel.shared
    @State private var showsSettings = false
    @State private var paywall: PaywallSource?
    @State private var premiumHook = PremiumHook.premium
    @State private var vaultLock = VaultLock.shared
    @State private var changesVaultCode = false
    @State private var confirmsVaultHide = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    private let advisor = HomeAdvisor.shared
    private let premium = PremiumAccess.shared
    @State private var quota = DailySwipeQuota.photos
    /// The gift being opened full screen.
    @State private var openedGift: SwipeGift?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: colorScheme == .light ? DS.Spacing.l : DS.Spacing.xl) {
                header
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.l) {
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
        .sheet(item: $paywall) { source in PaywallView(source: source) }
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
        .sheet(isPresented: $changesVaultCode) { VaultChangeCodeSheet() }
        .sheet(isPresented: $confirmsVaultHide) { VaultHideSheet(onConfirm: hideVault) }
        .onAppear {
            advisor.refresh()
            // Back from a mode, maybe after a cleanup — fresh figures in the header.
            refreshStanding()
            refreshPremiumHook(newVisit: true)
        }
        // Leaving for a mode ends a pending «Вернуть»: it shouldn't greet you on the way back.
        .onDisappear { advisor.settleSkip() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            advisor.refresh()
            refreshStanding()
            // A new day may have brought fresh limits — «Снять лимит» goes away.
            refreshPremiumHook(newVisit: false)
        }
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
        withAnimation(.easeOut(duration: 0.3)) { openedGift = nil }
        guard thenSwipe else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            open(.swipePhotos)
        }
    }

    /// First launch with the welcome gift waiting: it's the only accent on Home.
    /// The hero tile, the Premium pill and the vault go neutral, the recommendation steps aside.
    private var focusesGift: Bool {
        quota.pendingGift?.isWelcome == true
    }

    /// The hero tile's swipe count — free users, once today's gift is opened.
    private var swipeBalance: ModeTile.SwipeBalance? {
        guard !premium.isPremium, quota.pendingGift == nil else { return nil }
        return ModeTile.SwipeBalance(remaining: quota.remaining, streak: quota.streak)
    }

    // MARK: Recommendation

    @ViewBuilder
    private var recommendation: some View {
        if advisor.isVisible, !focusesGift {
            RecommendationDeck(advisor: advisor, isFeatured: quota.pendingGift == nil, onOpen: open)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
                    removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                ))
        }
    }

    /// Opening a mode — from the card or a tile — tells the advisor it was used.
    private func open(_ mode: AppMode) {
        advisor.didOpen(mode)
        onSelect(mode)
    }

    // MARK: Header

    @ViewBuilder
    private var header: some View {
        if colorScheme == .light {
            let stacked = typeSize > .large
            let row = stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Spacing.xs))
                : AnyLayout(HStackLayout(spacing: DS.Spacing.xs))

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                row {
                    if quota.pendingGift == nil {
                        screenTitle
                            .lineLimit(stacked ? nil : 1)
                            .minimumScaleFactor(0.85)
                            .layoutPriority(1)
                    } else if !stacked {
                        storageButton.layoutPriority(1)
                    }
                    HStack(spacing: DS.Spacing.xs) {
                        Spacer(minLength: 0)
                        premiumCorner
                        settingsButton
                    }
                }
                if quota.pendingGift == nil || stacked {
                    storageButton
                }
            }
        } else {
            standardHeader
        }
    }

    @ViewBuilder
    private var storageButton: some View {
        if let standing {
            Button(action: openSettings) {
                CleanupReadout(standing: standing)
                    .padding(.leading, DS.Spacing.xxs)
                    .contentShape(Rectangle().inset(by: -DS.Spacing.xs))
            }
            .buttonStyle(DSPressableButtonStyle())
            .accessibilityHint("Память и настройки приложения")
        }
    }

    private var screenTitle: some View {
        Text("Что чистим?")
            .dsFont(DS.Typography.display)
            .foregroundStyle(DS.Palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private var settingsButton: some View {
        Button(action: openSettings) {
            DSGlyphView(glyph: .gear, size: 20, weight: 0.09, color: DS.Palette.textPrimary)
                .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityLabel("Настройки")
    }

    private var standardHeader: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            HStack(spacing: DS.Spacing.xs) {
                premiumCorner
                    .layoutPriority(-1)

                Spacer(minLength: 0)

                headerControls
            }
            .animation(DS.Motion.standard, value: standing == nil)
            .animation(DS.Motion.standard, value: premium.isPremium)

            // While a gift waits, the gift card stands in for the title.
            if quota.pendingGift == nil {
                screenTitle
                    .transition(.opacity)
            }
        }
        .animation(DS.Motion.standard, value: quota.pendingGift == nil)
    }

    /// Free users: the gold pill to the paywall (just the gem if the row is tight).
    /// Premium: a quiet badge in its place.
    @ViewBuilder
    private var premiumCorner: some View {
        if premium.isPremium {
            Group {
                if colorScheme == .light {
                    ViewThatFits(in: .horizontal) {
                        PremiumStatusBadge()
                        PremiumStatusBadge(isCompact: true)
                    }
                } else {
                    PremiumStatusBadge()
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
        } else {
            let muted = focusesGift || colorScheme == .light
            ViewThatFits(in: .horizontal) {
                PremiumHomeButton(hook: premiumHook, isMuted: muted, action: openPaywall)
                PremiumHomeButton(hook: premiumHook, isCompact: true, isMuted: muted, action: openPaywall)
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
        let visit = newVisit ? HomeVisits.next() : max(0, HomeVisits.current - 1)
        premiumHook = PremiumHook.current(visit: visit)
    }

    /// What's left to free and the settings gear in one flat pill — a single button,
    /// since both lead to settings: that's where the space breakdown and free space live.
    private var headerControls: some View {
        Button(action: openSettings) {
            HStack(spacing: DS.Spacing.xs) {
                if let standing {
                    CleanupReadout(standing: standing)
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))

                    Capsule()
                        .fill(DS.Palette.stroke)
                        .frame(width: 1, height: 16)
                        .transition(.opacity)
                }

                DSGlyphView(glyph: .gear, size: 18, weight: 0.09, color: DS.Palette.textPrimary)
                    .frame(width: 18, height: 18)
            }
            .padding(.leading, standing == nil ? DS.Spacing.xs : DS.Spacing.s)
            // The gear's teeth reach its frame edge, the ring has air: a bit less on this side looks even.
            .padding(.trailing, standing == nil ? DS.Spacing.xs : 10)
            .frame(minWidth: 34, minHeight: 34)
            // Stays on one line; the title gives way first.
            .fixedSize()
            .background(Capsule().fill(DS.Palette.surface))
            .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
            // The whole pill takes the tap, not just the glyphs.
            .contentShape(.capsule)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Настройки")
        .accessibilityValue(standing.map { CleanupReadout(standing: $0).accessibilityText } ?? "")
        .accessibilityHint("Память и настройки приложения")
        .accessibilityAddTraits(.isButton)
    }

    /// The library estimate is cached until the library changes, so this is cheap on a return.
    private func refreshStanding() {
        Task {
            let estimate = await LibraryMeasurements.shared.cleanupEstimate()
            self.estimate = estimate
            standing = CleanupStanding(reclaimable: estimate.bytes, freed: CleanupProgress.freedBytes)
        }
    }

    private func openSettings() {
        DSHaptics.shared.play(.tap)
        showsSettings = true
    }

    // MARK: Modes

    private var grid: some View {
        VStack(spacing: DS.Spacing.grid) {
            if colorScheme == .light {
                lightModes
            } else {
                bentoModes
            }

            if !vaultLock.isHidden {
                VaultHomeCard(
                    action: {
                        DSHaptics.shared.play(.tap)
                        VaultLibrary.shared.isPresented = true
                    },
                    onChangeCode: { changesVaultCode = true },
                    onHide: { confirmsVaultHide = true },
                    isMuted: colorScheme == .light || focusesGift
                )
                .dsAppear(index: 7)
                .transition(.vaultTuck)
            }
        }
    }

    /// Each row pairs related actions. Let the labels size the row, including large text.
    private var lightModes: some View {
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: DS.Spacing.grid))
            : AnyLayout(HStackLayout(spacing: DS.Spacing.grid))
        return VStack(spacing: DS.Spacing.grid) {
            row {
                compactTile(.swipePhotos, figure: premium.isPremium ? .unlimited : nil, balance: swipeBalance)
                compactTile(.swipeVideos, figure: videoFigure)
            }
            row {
                compactTile(.similarPhotos, figure: similarFigure)
                compactTile(.junkPhotos, figure: junkFigure)
            }
            row {
                compactTile(.compressPhotos)
                compactTile(.compressVideos)
            }
        }
    }

    private func compactTile(
        _ mode: AppMode, figure: ModeTile.Figure? = nil, balance: ModeTile.SwipeBalance? = nil
    ) -> some View {
        ModeTile(mode: mode, style: .compact, figure: figure, swipeBalance: balance) { open(mode) }
    }

    // MARK: Bento grid
    //
    //  ┌────────┬────────┐
    //  │        │ video  │
    //  │  hero  ├────────┤
    //  │        │  junk  │
    //  ├────────┴────────┤
    //  │     similar     │
    //  ├────────┬────────┤
    //  │ photo↓ │ video↓ │
    //  └─────────────────┘

    private var bentoModes: some View {
        let tile = DS.Size.tile
        let gap = DS.Spacing.grid

        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                ModeTile(mode: .swipePhotos, style: .hero, swipeBalance: swipeBalance, isMuted: focusesGift) { open(.swipePhotos) }
                    .dsAppear(index: 1)
                    .frame(height: tile * 2 + gap)

                VStack(spacing: gap) {
                    tileView(.swipeVideos, figure: videoFigure, index: 2)
                        .frame(height: tile)
                    tileView(.junkPhotos, figure: junkFigure, index: 3)
                        .frame(height: tile)
                }
            }

            tileView(.similarPhotos, figure: similarFigure, index: 4)
                .frame(height: tile)

            HStack(spacing: gap) {
                tileView(.compressPhotos, index: 5)
                tileView(.compressVideos, index: 6)
            }
            .frame(height: tile)
        }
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
                text: "Сейф скрыт",
                swatch: .vault,
                // A change of mind right away needs no code — it was you a second ago.
                action: .init(title: "Вернуть") {
                    DSHaptics.shared.play(.undo)
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { VaultLock.shared.reveal() }
                },
                key: "vault.visibility"
            )
        }
    }

    // MARK: Tile figures

    private static func count(_ value: Int, _ one: String, _ few: String, _ many: String) -> String {
        "\(value.formatted(.number.locale(DS.Format.locale))) \(DS.Format.plural(value, one, few, many))"
    }

    /// Every video in the library: «7 видео · 403 МБ».
    private var videoFigure: ModeTile.Figure {
        guard let videos = estimate?.videos else { return .loading }
        guard videos.count > 0 else { return .clean("Видео нет") }
        return .found(count: Self.count(videos.count, "видео", "видео", "видео"), bytes: videos.bytes)
    }

    /// The last junk scan: «312 фото · 1,1 ГБ».
    private var junkFigure: ModeTile.Figure {
        if junk.isSearching { return .searching }
        guard let numbers = advisor.numbers else { return .loading }
        guard numbers.junkScanned else { return .unchecked }
        guard numbers.junkCount > 0 else { return .clean("Мусора нет") }
        return .found(count: Self.count(numbers.junkCount, "фото", "фото", "фото"), bytes: numbers.junkBytes)
    }

    /// The last similar scan: «46 групп · 1,4 ГБ» — what deleting all but the best frees.
    private var similarFigure: ModeTile.Figure {
        if similar.isSearching { return .searching }
        guard let numbers = advisor.numbers else { return .loading }
        guard numbers.similarScanned else { return .unchecked }
        guard numbers.similarGroups > 0 else { return .clean("Похожих нет") }
        return .found(count: Self.count(numbers.similarGroups, "группа", "группы", "групп"), bytes: numbers.similarBytes)
    }

    private func tileView(_ mode: AppMode, figure: ModeTile.Figure? = nil, index: Int) -> some View {
        ModeTile(mode: mode, figure: figure) { open(mode) }
            .dsAppear(index: index)
    }
}

#Preview("Home — Light") {
    NavigationStack { HomeView { _ in } }
}

#Preview("Home — Dark") {
    NavigationStack { HomeView { _ in } }
        .preferredColorScheme(.dark)
}
