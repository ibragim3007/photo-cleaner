import SwiftUI

/// «Похожие»: duplicates (same picture, safe to clean) and similar shots
/// (same moment, worth a look), each group with the best photo marked.
///
/// Work can stop at any group: decisions are saved per photo, a group is gone
/// once it's deleted from or kept, and the screen reopens where it was left.
///
/// Opened from onboarding with a `tour`, «Продолжить» stays at the bottom and leads home:
/// a quiet link while something is checked for deletion, the main button once nothing is.
struct SimilarScreen: View {
    @State private var viewModel = SimilarViewModel.shared
    @State private var paywall: PaywallRequest?
    @State private var isChoosingScope = false
    @State private var viewMode: DSViewMode = .grid
    @State private var pass = SimilarSeriesPass()
    @State private var showingReview = false
    @State private var isHiding = false
    @State private var isMenuOpen = false
    @State private var isTabPanelOpen = false
    /// The reviewed photo open full screen, and whether the viewer is up.
    @State private var previewID: String?
    @State private var isPreviewing = false
    /// What the viewer pages through: kept as opened, so «Не удалять» doesn't pull a page away.
    @State private var previewPhotos: [SimilarPhoto] = []
    @Namespace private var previewZoom
    /// Asked once, over the first groups; the answer is kept and «…» changes it.
    @State private var hasChosenMode = false
    /// Kept from the first init, so the try-out doesn't vanish mid-way.
    @State private var tour: OnboardingTour?
    @Environment(\.scenePhase) private var scenePhase

    init(tour: OnboardingTour? = nil) {
        _tour = State(initialValue: tour)
        // The onboarding tour keeps to the grid.
        if tour == nil, let saved = SimilarModeStore.mode {
            _viewMode = State(initialValue: saved)
            _hasChosenMode = State(initialValue: true)
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .swipeReviewBackground(isSwiping)
            .navigationTitle(AppMode.similarPhotos.title)
            .navigationBarTitleDisplayMode(.inline)
            // Card swipes must never pop the screen; the back button still works.
            .disablesSwipeBack(isSwiping)
            .toolbar {
                // Over the mode choice, just the screen's name.
                if !isChoosingMode, viewModel.libraryState == .ready, !viewModel.isEmpty || isSwiping {
                    ToolbarItem(placement: .principal) { tabButton }
                    // The grid / one-series switch lives in «…»: the title already switches tabs.
                    ToolbarItem(placement: .topBarTrailing) {
                        DSMoreButton(isOpen: isMenuOpen, isBusy: isHiding, hasBadge: isSwiping && currentGroup != nil && deletionCount > 0) { setMenu(open: !isMenuOpen) }
                            .disabled(isBusy)
                    }
                } else if viewModel.showsScope, viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Choose the search period", systemImage: "calendar") { isChoosingScope = true }
                    }
                }
            }
            .onChange(of: viewModel.tab) { resetPass() }
            .onChange(of: viewModel.libraryState, initial: true) { _, state in
                guard state == .ready else { return }
                // One group needs no question, now or when a rescan finds more.
                if !viewModel.isEmpty, groupCount == 1 { hasChosenMode = true }
                resetPass()
            }
            .onChange(of: viewMode) {
                if tour == nil { SimilarModeStore.mode = viewMode }
                isMenuOpen = false
                isTabPanelOpen = false
                resetPass()
            }
            .onChange(of: viewModel.scope) { resetPass() }
            .onChange(of: viewModel.swipeRevision) {
                guard isSwiping, pass.undo?.revision != viewModel.swipeRevision else { return }
                pass.completed.formIntersection(viewModel.openVisibleGroups.map(\.id))
                pass.focusedID = nil
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: DS.Spacing.xxs) {
                    if !isSwiping, !isChoosingMode, viewModel.libraryState == .ready, !viewModel.deletablePhotos.isEmpty {
                        deleteBar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if let tour, showsTourContinue {
                        tourContinue(tour)
                            .transition(.opacity)
                    }
                }
            }
            // Over the bottom bar too, so the scrim dims the whole screen.
            .overlay(alignment: .topTrailing) { menuLayer }
            .overlay(alignment: .top) { tabPanelLayer }
            .animation(.spring(response: 0.42, dampingFraction: 0.8), value: isSwiping || viewModel.deletablePhotos.isEmpty)
            .animation(DS.Motion.standard, value: viewMode)
            // Swipes have their own haptics.
            .sensoryFeedback(.selection, trigger: isSwiping ? nil : viewModel.selection) { old, new in
                old != nil && new != nil
            }
            .dsToast($viewModel.toast)
            .task { await viewModel.load() }
            // The scan keeps going without the screen — the snackbar takes over.
            .showsBackgroundJob(viewModel)
            .onDisappear { viewModel.toast = nil }
            .sheet(isPresented: $isChoosingScope) {
                SimilarScopeChooser(
                    style: .change,
                    options: viewModel.scopeOptions,
                    libraryCount: viewModel.libraryCount,
                    current: viewModel.scope,
                    recommended: viewModel.recommendedScope
                ) { scope in
                    isChoosingScope = false
                    Task { await viewModel.choose(scope) }
                }
                .dsScreenBackground()
                .presentationDetents([.fraction(0.8), .large])
                .presentationDragIndicator(.visible)
            }
            .fullScreenCover(item: $paywall) { request in
                PaywallView(source: request.source, subject: request.subject)
            }
            // The day's last free group just got cleaned while more wait behind the lock.
            .onChange(of: viewModel.quota.isExhausted) { wasExhausted, isExhausted in
                guard !wasExhausted, isExhausted, !viewModel.isEmpty else { return }
                PaywallAnalytics.limitReached(viewModel.quota)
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
            SimilarScanningView(progress: viewModel.progress, waitingBehind: viewModel.waitingBehind)

        case .choosingScope:
            SimilarScopeChooser(
                style: .firstScan,
                options: viewModel.scopeOptions,
                libraryCount: viewModel.libraryCount,
                current: viewModel.scope,
                recommended: viewModel.recommendedScope
            ) { scope in
                Task { await viewModel.choose(scope) }
            }

        case .denied:
            DSEmptyState(
                systemName: "photo.badge.exclamationmark",
                tint: DS.Palette.Tint.lagoon,
                title: String(localized: "Photo access needed"),
                message: String(localized: "Allow full access to your library in Settings to look for duplicates")
            ) {
                VStack(spacing: DS.Spacing.xs) {
                    Button("Open Settings", action: viewModel.openSettings)
                        .buttonStyle(DSPrimaryButtonStyle())
                    if let tour {
                        TourContinueButton(isQuiet: true, action: tour.onFinish)
                    }
                }
            }

        case .ready where isChoosingMode:
            SimilarModeChooser(
                groups: groupCount,
                photos: SimilarViewModel.Tab.allCases.reduce(0) { $0 + viewModel.photoCount(for: $1) }
            ) { mode in
                SimilarModeStore.mode = mode
                withAnimation(DS.Motion.standard) {
                    viewMode = mode
                    hasChosenMode = true
                }
            }
            .transition(.opacity)

        case .ready where isSwiping:
            swipeContent

        case .ready where viewModel.isEmpty:
            DSEmptyState(
                systemName: "sparkles",
                tint: DS.Palette.Tint.lagoon,
                title: String(localized: "All clean"),
                message: viewModel.scope == .all
                    ? String(localized: "No duplicates or similar photos left. Your library is in good shape")
                    : String(localized: "No duplicates or similar photos left \(viewModel.scope.phrase)")
            ) {
                VStack(spacing: DS.Spacing.s) {
                    if let tour {
                        TourContinueButton(action: tour.onFinish)
                    }
                    if let next = viewModel.nextScope {
                        moreCard(next)
                    }
                    Button {
                        Task { await viewModel.scan() }
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            if viewModel.isRefreshing { ProgressView() }
                            Text(viewModel.isRefreshing ? "Checking…" : "Check Again")
                        }
                    }
                    .buttonStyle(.dsSecondary)
                    .disabled(viewModel.isRefreshing)
                }
            }

        case .ready:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DS.Spacing.xl) {
                    let groups = viewModel.openVisibleGroups
                    let locked = viewModel.lockedSummary(for: viewModel.tab)
                    if groups.isEmpty && locked.isEmpty {
                        tabEmptyState
                            .padding(.top, DS.Spacing.xl)
                        if let next = viewModel.nextScope {
                            moreCard(next)
                                .padding(.horizontal, DS.Spacing.screen)
                        }
                    } else {
                        ForEach(groups) { group in
                            section(group)
                                .transition(.asymmetric(
                                    insertion: .opacity,
                                    removal: .opacity.combined(with: .scale(scale: 0.9)).combined(with: .move(edge: .leading))
                                ))
                        }
                        if !locked.isEmpty {
                            SimilarLockedBlock(summary: locked, quota: viewModel.quota) {
                                DSHaptics.shared.play(.tap)
                                paywall = PaywallRequest(source: .similar, subject: PaywallSubject(
                                    ids: locked.covers.map(\.id), count: locked.photos, bytes: locked.bytes
                                ))
                            }
                            .padding(.horizontal, DS.Spacing.screen)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        }
                        if let next = viewModel.nextScope {
                            moreCard(next)
                                .padding(.horizontal, DS.Spacing.screen)
                                .transition(.opacity)
                        }
                    }
                }
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xl)
                .animation(DS.Motion.standard, value: viewModel.tab)
            }
            .id(viewModel.tab)
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.scan() }
        }
    }

    // MARK: Swipes

    /// With nothing found and nothing sorted, the «Всё чисто» screen stands in for the cards.
    private var isSwiping: Bool {
        viewMode == .swipe && !(viewModel.isEmpty && pass.completed.isEmpty)
    }

    private var groupCount: Int { viewModel.duplicates.count + viewModel.similar.count }

    private func resetPass() {
        showingReview = false
        pass = SimilarSeriesPass()
        if isSwiping {
            pass.completed = Set(viewModel.openVisibleGroups.filter(viewModel.isReviewed).map(\.id))
        }
    }

    private var currentGroup: SimilarGroup? {
        guard isSwiping, !showingReview else { return nil }
        return viewModel.openVisibleGroups.first { !pass.completed.contains($0.id) }
    }

    @ViewBuilder
    private var swipeContent: some View {
        if let group = currentGroup {
            SimilarSeriesView(group: group, focusedID: $pass.focusedID) { keeper in
                guard group.id == currentGroup?.id else { return }
                withAnimation(DS.Motion.standard) {
                    guard let undo = viewModel.review(group, keeping: keeper) else { return }
                    pass.advance(undo)
                }
            }
            .id(group.id)
            .transition(.opacity)
            .disabled(isHiding)
        } else {
            seriesSummary
        }
    }

    private var deletionCount: Int {
        isSwiping ? viewModel.reviewedPhotos(in: pass.completed).count : viewModel.deletablePhotos.count
    }

    /// The same «к удалению» grid as the swipe mode's review: three columns, a «back out»
    /// arrow on each photo, the red button pinned to the bottom. A tap opens the photo full screen.
    private var seriesSummary: some View {
        let photos = viewModel.reviewedPhotos(in: pass.completed)
        let bytes = photos.reduce(Int64(0)) { $0 + $1.bytes }
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3), spacing: DS.Spacing.xs) {
                    ForEach(photos) { photo in
                        DeletionQueueCell(asset: photo.asset, removeLabel: String(localized: "Keep")) {
                            withAnimation(DS.Motion.standard) { viewModel.setMarked(false, photo) }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                        .onTapGesture { openPreview(photo, in: photos) }
                        .matchedTransitionSource(id: photo.id, in: previewZoom) { source in
                            source.clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                        }
                        .id(photo.id)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                        .accessibilityElement(children: .contain)
                        .accessibilityAction(named: Text("Opens full screen")) { openPreview(photo, in: photos) }
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.s)
                .padding(.bottom, DS.Spacing.xl)
                .animation(DS.Motion.standard, value: photos.map(\.id))
            }
            // Paging in the viewer keeps its cell on screen, so the zoom closes onto it.
            .onChange(of: previewID) { _, id in
                if isPreviewing, let id { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .overlay {
            if photos.isEmpty {
                DSEmptyState(
                    systemName: "checkmark",
                    tint: DS.Palette.Tint.keep,
                    title: String(localized: "Empty"),
                    message: String(localized: "Nothing selected for deletion")
                ) { EmptyView() }
            }
        }
        // A system bar: the same scroll-edge ground as the navigation bar on top.
        .safeAreaBar(edge: .bottom) {
            // One loud action; the way on is a quiet link, as «Оставить все» on the series card.
            VStack(spacing: DS.Spacing.xxs) {
                if !photos.isEmpty {
                    Button {
                        ProGate.run(.similarDelete, on: photos, paywall: $paywall) {
                            Task { await viewModel.deleteReviewed(photos, in: pass.completed) }
                        }
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            ProActionIcon()
                            Text("Delete \(photos.count) photos · \(DS.Format.bytes(bytes))")
                                .contentTransition(.numericText())
                        }
                    }
                    .buttonStyle(.dsDestructive)
                }
                if showingReview {
                    summaryLink(String(localized: "Keep Sorting")) { showingReview = false }
                } else if let next = viewModel.nextTab {
                    summaryLink(String(localized: "Next: \(next.title.lowercased())")) { viewModel.tab = next }
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.s)
            .padding(.bottom, DS.Spacing.xs)
        }
        .fullScreenCover(isPresented: $isPreviewing) {
            SimilarPhotoViewer(
                photos: previewPhotos,
                selection: $previewID,
                isMarked: viewModel.isMarked,
                setMarked: viewModel.setMarked
            )
            .navigationTransition(.zoom(sourceID: previewID ?? "", in: previewZoom))
        }
        .disabled(viewModel.deletingID != nil)
    }

    private func openPreview(_ photo: SimilarPhoto, in photos: [SimilarPhoto]) {
        previewPhotos = photos
        previewID = photo.id
        isPreviewing = true
    }

    private func summaryLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .dsFont(DS.Typography.button)
                .foregroundStyle(DS.Palette.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    /// Free users see every group and pick freely; deleting is Premium's.
    private func deleteSelected() {
        ProGate.run(.similarDelete, on: viewModel.deletablePhotos, paywall: $paywall) {
            Task { await viewModel.deleteSelected() }
        }
    }

    /// «Проверить ещё»: widens the scope by the next stretch back in time.
    private func moreCard(_ option: SimilarScopeOption) -> some View {
        SimilarMoreCard(option: option) {
            DSHaptics.shared.play(.tap)
            Task { await viewModel.choose(option.scope) }
        }
    }

    private func section(_ group: SimilarGroup) -> some View {
        SimilarGroupSection(
            group: group,
            selection: viewModel.selection,
            isReviewed: viewModel.isReviewed(group),
            isDeleting: viewModel.deletingID == group.id,
            onToggle: { photo in viewModel.toggle(photo, in: group) },
            onSelectSuggested: { withAnimation(DS.Motion.standard) { viewModel.selectSuggested(in: group) } },
            onKeepAll: { withAnimation(DS.Motion.standard) { viewModel.keepAll(group) } },
            onMakeBest: { photo in withAnimation(DS.Motion.standard) { viewModel.makeBest(photo, in: group) } },
            onDelete: {
                ProGate.run(.similarDelete, on: viewModel.selectedPhotos(in: group), paywall: $paywall) {
                    Task { await viewModel.delete(group) }
                }
            }
        )
    }

    // MARK: Header

    private var isBusy: Bool { isHiding || viewModel.deletingID != nil }

    private var seriesTotal: Int { viewModel.openVisibleGroups.count + pass.keptCount }

    /// After a scan, before the groups: grid or one series at a time. The try-out keeps to the grid.
    private var isChoosingMode: Bool {
        tour == nil && !hasChosenMode && viewModel.libraryState == .ready && groupCount > 1
    }

    private var tabButton: some View {
        SimilarTabButton(
            tab: viewModel.tab,
            detail: currentGroup != nil ? String(localized: "Series \(pass.position) of \(seriesTotal)") : nil,
            isRefreshing: viewModel.isRefreshing,
            isOpen: isTabPanelOpen
        ) {
            setTabPanel(open: !isTabPanelOpen)
        }
        .disabled(isBusy)
    }

    private func setTabPanel(open: Bool) {
        DSHaptics.shared.play(.tap)
        if open { isMenuOpen = false }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { isTabPanelOpen = open }
    }

    /// Drops from the title, like the period panel on the photo swipes.
    private var tabPanelLayer: some View {
        ZStack(alignment: .top) {
            if isTabPanelOpen {
                Rectangle()
                    .fill(DS.Palette.scrim)
                    .ignoresSafeArea()
                    .onTapGesture { setTabPanel(open: false) }
                    .transition(.opacity)
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)

                SimilarTabPanel(selection: viewModel.tab, groups: { viewModel.groups(for: $0).count }) { tab in
                    setTabPanel(open: false)
                    guard tab != viewModel.tab else { return }
                    // Let the panel fold away before the list changes.
                    Task {
                        try? await Task.sleep(for: .milliseconds(160))
                        withAnimation(DS.Motion.standard) { viewModel.tab = tab }
                    }
                }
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

    private func setMenu(open: Bool) {
        if open { isTabPanelOpen = false }
        withAnimation(DS.Motion.standard) { isMenuOpen = open }
    }

    /// The «…» drop-down, the same panel as on the swipe deck.
    @ViewBuilder
    private var menuLayer: some View {
        if viewModel.libraryState == .ready, !viewModel.isEmpty || isSwiping {
            ZStack(alignment: .topTrailing) {
                if isMenuOpen {
                    Rectangle()
                        .fill(DS.Palette.scrim)
                        .ignoresSafeArea()
                        .onTapGesture { setMenu(open: false) }
                        .transition(.opacity)
                        .accessibilityLabel("Close")
                        .accessibilityAddTraits(.isButton)
                }

                DSActionMenuPanel { menuRows }
                    .environment(\.dsMenuDismiss) { setMenu(open: false) }
                    .padding(.top, DS.Spacing.xs)
                    .padding(.trailing, DS.Spacing.s)
                    .scaleEffect(isMenuOpen ? 1 : 0.88, anchor: .topTrailing)
                    .opacity(isMenuOpen ? 1 : 0)
                    .allowsHitTesting(isMenuOpen)
                    .accessibilityHidden(!isMenuOpen)
            }
        }
    }

    @ViewBuilder
    private var menuRows: some View {
        // The onboarding tour keeps the mode it opened in.
        if tour == nil {
            DSViewModeMenuRow(mode: $viewMode, swatch: .lagoon, swipeTitle: String(localized: "One Series at a Time"))
        }
        if isSwiping {
            if let undo = pass.undo, undo.revision == viewModel.swipeRevision {
                Button {
                    if viewModel.undoReview(undo) {
                        pass.goBack()
                        showingReview = false
                    }
                } label: {
                    DSMenuLabel(title: String(localized: "Undo Last"), glyph: .restart)
                }
            }
            if let group = currentGroup {
                if !pass.completed.isEmpty {
                    Button { showingReview = true } label: {
                        DSMenuLabel(title: String(localized: "Review"), glyph: .compare, count: deletionCount)
                    }
                }
                if !VaultLock.shared.isHidden, let photo = group.photos.first(where: { $0.id == (pass.focusedID ?? group.bestID) }) {
                    Button { hide(photo) } label: {
                        DSMenuLabel(title: String(localized: "Hide in Vault"), glyph: .lock, swatch: .vault)
                    }
                }
            }
        } else if !viewModel.openVisibleGroups.isEmpty {
            Button {
                withAnimation(DS.Motion.standard) { viewModel.toggleAll() }
            } label: {
                // Ticks are for deletion, so the row wears the bin; clearing them turns it back.
                if viewModel.allSuggestedSelected {
                    DSMenuLabel(title: String(localized: "Deselect All"), glyph: .restart)
                } else {
                    DSMenuLabel(title: String(localized: "Select All"), glyph: .trash, swatch: .delete)
                }
            }
        }
        if viewModel.showsScope {
            Button { isChoosingScope = true } label: {
                DSMenuLabel(title: viewModel.scope.title, glyph: .gridSpot, swatch: .lagoon)
            }
        }
        if isSwiping, !pass.completed.isEmpty {
            DSMenuDivider()
            Button(role: .destructive) {
                pass = SimilarSeriesPass()
                showingReview = false
            } label: {
                DSMenuLabel(title: String(localized: "Start Over"), glyph: .restart, swatch: .delete)
            }
        }
    }

    private func hide(_ photo: SimilarPhoto) {
        isHiding = true
        Task {
            defer { isHiding = false }
            if await VaultLibrary.shared.hide([photo.asset]) == .hidden {
                viewModel.forgetHidden(photo.id)
                pass.focusedID = nil
            }
        }
    }

    private var tabEmptyState: some View {
        let isDuplicates = viewModel.tab == .duplicates
        return DSEmptyState(
            systemName: isDuplicates ? "checkmark.seal" : "sparkles",
            tint: DS.Palette.Tint.lagoon,
            title: isDuplicates ? String(localized: "No duplicates") : String(localized: "No similar photos"),
            message: String(localized: "Everything here is sorted")
        )
    }

    // MARK: Try-out

    /// While scanning and over the groups; the empty and no-access states carry their own.
    private var showsTourContinue: Bool {
        switch viewModel.libraryState {
        case .loading: true
        case .ready: !viewModel.isEmpty
        case .denied, .choosingScope: false
        }
    }

    /// Quiet while scanning or while anything is checked for deletion (in the bar or a group's
    /// own «Удалить»); the main button once nothing is.
    private func tourContinue(_ tour: OnboardingTour) -> some View {
        let isQuiet = viewModel.libraryState == .loading || viewModel.selectedBytes > 0 || !viewModel.deletablePhotos.isEmpty
        return TourContinueButton(isQuiet: isQuiet, action: tour.onFinish)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, isQuiet ? 0 : DS.Spacing.xs)
            .animation(DS.Motion.standard, value: isQuiet)
    }

    // MARK: Delete bar

    private var deleteBar: some View {
        let count = viewModel.deletablePhotos.count
        let bytes = viewModel.deletableBytes
        let isDeleting = viewModel.deletingID == SimilarViewModel.bulkDeletionID
        return HStack(spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count) photos")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(viewModel.tab == .duplicates
                     ? DS.Format.bytes(bytes)
                     : String(localized: "\(DS.Format.bytes(bytes)) · in reviewed groups"))
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(bytes)))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .animation(.snappy, value: viewModel.selection)

            Spacer(minLength: DS.Spacing.xs)

            Button {
                deleteSelected()
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    if isDeleting {
                        ProgressView().tint(DS.Swatch.delete.onFill)
                    } else {
                        ProActionIcon {
                            Image(systemName: "trash.fill")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                    }
                    Text("Delete")
                }
            }
            .buttonStyle(.dsDestructive)
            .fixedSize()
            .disabled(viewModel.deletingID != nil)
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

// MARK: - Mode

/// How the user likes to sort «Похожие»; `nil` until they pick.
enum SimilarModeStore {
    private static let key = "similar.viewMode"

    static var mode: DSViewMode? {
        get {
            switch UserDefaults.standard.string(forKey: key) {
            case "grid": .grid
            case "swipe": .swipe
            default: nil
            }
        }
        set {
            UserDefaults.standard.set(newValue.map { $0 == .swipe ? "swipe" : "grid" }, forKey: key)
        }
    }
}

// MARK: - Scanning

/// Progress ring with the phase the scanner is in.
struct SimilarScanningView: View {
    let progress: SimilarScanProgress
    /// Still in line behind a compression or another scan: what it waits for, in the genitive.
    var waitingBehind: String? = nil

    private var title: String {
        if waitingBehind != nil { return String(localized: "Queued") }
        return switch progress.phase {
        case .reading: String(localized: "Reading your library")
        case .fingerprinting: String(localized: "Studying your photos")
        case .comparing: String(localized: "Comparing shots")
        case .ranking: String(localized: "Picking the best ones")
        }
    }

    private var detail: String {
        if let waitingBehind { return String(localized: "Starts after \(waitingBehind)") }
        let locale = DS.Format.locale
        // Before a phase knows its size, show the overall share — still a real number.
        guard progress.total > 0 else { return progress.overall.formatted(.percent.precision(.fractionLength(0)).locale(locale)) }
        return String(localized: "\(progress.done) of \(progress.total)")
    }

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            DSProgressRing(progress: progress.overall, swatch: .lagoon, lineWidth: 10) {
                ModeIllustration(mode: .similarPhotos, size: 72, ground: .surface)
            }
            .frame(width: 128, height: 128)

            VStack(spacing: DS.Spacing.xxs) {
                Text(title)
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .contentTransition(.opacity)
                Text(detail)
                    .dsFont(DS.Typography.callout)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .animation(.smooth, value: progress)

            HStack(spacing: 6) {
                if progress.isCooling {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DS.Swatch.amber.ink)
                    Text("Your phone is warm, so we're scanning more gently")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                } else {
                    DSGlyphView(glyph: .shield, size: 16, weight: 0.1, color: DS.Palette.Tint.lagoon)
                    Text("Photos never leave your iPhone")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textTertiary)
                }
            }
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, 6)
            .background(Capsule().fill(DS.Palette.surfaceMuted))
            .padding(.top, DS.Spacing.xs)
            .contentTransition(.opacity)
            .animation(DS.Motion.standard, value: progress.isCooling)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { SimilarScreen() }
}
