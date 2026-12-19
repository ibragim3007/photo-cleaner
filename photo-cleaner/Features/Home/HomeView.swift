import SwiftUI

/// Main menu: a bento grid of cleaning modes.
struct HomeView: View {
    let onSelect: (AppMode) -> Void

    @State private var storage: DeviceStorage?
    @State private var showsSettings = false
    @State private var paywall: PaywallSource?
    @State private var premiumHook = PremiumHook.premium
    /// Space still sitting in «Недавно удалённые» after cleanups here.
    @State private var recentlyDeleted: (bytes: Int64, oldest: Date)?
    /// Went to «Фото» from the card this visit — the card offers «Готово» on return.
    @State private var openedPhotos = false
    @State private var vaultLock = VaultLock.shared
    @State private var changesVaultCode = false
    @State private var confirmsVaultHide = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    private let advisor = HomeAdvisor.shared
    private let premium = PremiumAccess.shared
    @State private var quota = DailySwipeQuota.photos
    /// The gift being opened full screen.
    @State private var openedGift: SwipeGift?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                header
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.l) {
                    giftCard
                    recentlyDeletedNotice
                    recommendation
                    grid
                }
                .animation(DS.Motion.standard, value: advisor.isVisible)
                .animation(DS.Motion.standard, value: recentlyDeleted?.bytes)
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
        .task { storage = DeviceStorage.current() }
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
        .sheet(isPresented: $changesVaultCode) { VaultChangeCodeSheet() }
        .sheet(isPresented: $confirmsVaultHide) { VaultHideSheet(onConfirm: hideVault) }
        .onAppear {
            refreshRecentlyDeleted()
            advisor.refresh()
            refreshPremiumHook(newVisit: true)
        }
        // Leaving for a mode ends a pending «Вернуть»: it shouldn't greet you on the way back.
        .onDisappear { advisor.settleSkip() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refreshRecentlyDeleted()
            advisor.refresh()
            // A new day may have brought fresh limits — «Снять лимит» goes away.
            refreshPremiumHook(newVisit: false)
        }
        // Back from settings (maybe after a cleanup elsewhere) — fresh numbers in the chip.
        .onChange(of: showsSettings) { _, shows in
            if !shows { storage = DeviceStorage.current() }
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

    // MARK: «Недавно удалённые»

    @ViewBuilder
    private var recentlyDeletedNotice: some View {
        if let recentlyDeleted {
            RecentlyDeletedCard(
                bytes: recentlyDeleted.bytes,
                oldest: recentlyDeleted.oldest,
                openedPhotos: openedPhotos,
                onOpenPhotos: openPhotos,
                onDone: closeRecentlyDeleted
            )
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
                removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
            ))
        }
    }

    private func refreshRecentlyDeleted() {
        let waiting = RecentlyDeletedLedger.waitingForNotice()
        // Something new was deleted since the trip to «Фото» — start over with «Открыть».
        if waiting?.bytes != recentlyDeleted?.bytes, recentlyDeleted != nil { openedPhotos = false }
        recentlyDeleted = waiting
    }

    private func openPhotos() {
        DSHaptics.shared.play(.tap)
        guard let url = URL(string: "photos-redirect://") else { return }
        openURL(url)
        openedPhotos = true
    }

    private func closeRecentlyDeleted() {
        DSHaptics.shared.play(.tap)
        RecentlyDeletedLedger.markNoticeHandled()
        openedPhotos = false
        recentlyDeleted = nil
    }

    // MARK: Recommendation

    @ViewBuilder
    private var recommendation: some View {
        if advisor.isVisible, !focusesGift {
            RecommendationDeck(advisor: advisor, onOpen: open)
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

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            HStack(spacing: DS.Spacing.xs) {
                premiumCorner
                    .layoutPriority(-1)

                Spacer(minLength: 0)

                headerControls
            }
            .animation(DS.Motion.standard, value: storage)
            .animation(DS.Motion.standard, value: premium.isPremium)

            // While a gift waits, the gift card stands in for the title.
            if quota.pendingGift == nil {
                Text("Что чистим?")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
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
            PremiumStatusBadge()
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
        } else {
            ViewThatFits(in: .horizontal) {
                PremiumHomeButton(hook: premiumHook, isMuted: focusesGift, action: openPaywall)
                PremiumHomeButton(hook: premiumHook, isCompact: true, isMuted: focusesGift, action: openPaywall)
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

    /// Free space and the settings gear in one flat pill — a single button,
    /// since both lead to settings: that's where the space breakdown lives.
    private var headerControls: some View {
        Button(action: openSettings) {
            HStack(spacing: DS.Spacing.xs) {
                if let storage {
                    StorageReadout(storage: storage)
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))

                    Capsule()
                        .fill(DS.Palette.stroke)
                        .frame(width: 1, height: 16)
                        .transition(.opacity)
                }

                DSGlyphView(glyph: .gear, size: 18, weight: 0.09, color: DS.Palette.textPrimary)
                    .frame(width: 18, height: 18)
            }
            .padding(.leading, storage == nil ? DS.Spacing.xs : DS.Spacing.s)
            // The gear's teeth reach its frame edge, the ring has air: a bit less on this side looks even.
            .padding(.trailing, storage == nil ? DS.Spacing.xs : 10)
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
        .accessibilityValue(storage.map { "Свободно \($0.freeFormatted)" } ?? "")
        .accessibilityHint("Память и настройки приложения")
        .accessibilityAddTraits(.isButton)
    }

    private func openSettings() {
        DSHaptics.shared.play(.tap)
        showsSettings = true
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
    //  ├────────┴────────┤
    //  │      vault      │
    //  └─────────────────┘

    private var grid: some View {
        let tile = DS.Size.tile
        let gap = DS.Spacing.grid

        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                ModeTile(mode: .swipePhotos, style: .hero, swipeBalance: swipeBalance, isMuted: focusesGift) { open(.swipePhotos) }
                    .dsAppear(index: 1)
                    .frame(height: tile * 2 + gap)

                VStack(spacing: gap) {
                    tileView(.swipeVideos, index: 2)
                        .frame(height: tile)
                    tileView(.junkPhotos, index: 3)
                        .frame(height: tile)
                }
            }

            tileView(.similarPhotos, savings: advisor.similarSavings, index: 4)
                .frame(height: tile)

            HStack(spacing: gap) {
                tileView(.compressPhotos, index: 5)
                tileView(.compressVideos, index: 6)
            }
            .frame(height: tile)

            if !vaultLock.isHidden {
                VaultHomeCard(
                    action: {
                        DSHaptics.shared.play(.tap)
                        VaultLibrary.shared.isPresented = true
                    },
                    onChangeCode: { changesVaultCode = true },
                    onHide: { confirmsVaultHide = true },
                    isMuted: focusesGift
                )
                .dsAppear(index: 7)
                .transition(.vaultTuck)
            }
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

    private func tileView(_ mode: AppMode, style: ModeTile.Style = .regular, savings: Int64? = nil, index: Int) -> some View {
        ModeTile(mode: mode, style: style, savings: savings) { open(mode) }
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
