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
    @State private var paywall: PaywallSource?
    @State private var isChoosingScope = false
    @State private var viewMode: DSViewMode = .grid
    @State private var swipeSession = SwipeReviewSession<SimilarSwipeItem>()
    /// Kept from the first init, so the try-out doesn't vanish mid-way.
    @State private var tour: OnboardingTour?
    @Environment(\.scenePhase) private var scenePhase

    init(tour: OnboardingTour? = nil) {
        _tour = State(initialValue: tour)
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
                if isSwiping {
                    if swipeSession.source == swipeSource, swipeSession.done < swipeSession.total {
                        ToolbarItem(placement: .principal) {
                            SwipeCountHeader(
                                position: swipeSession.done + 1,
                                total: swipeSession.total,
                                done: swipeSession.done,
                                swatch: .lagoon,
                                accessibilityPrefix: String(localized: "\(viewModel.tab.title), photo ")
                            )
                        }
                    }
                } else if viewModel.showsScope, viewModel.libraryState != .choosingScope, viewModel.libraryState != .denied {
                    ToolbarItem(placement: .principal) {
                        SimilarScopeTitle(title: AppMode.similarPhotos.title, scope: viewModel.scope) {
                            DSHaptics.shared.play(.tap)
                            isChoosingScope = true
                        }
                    }
                }
                if !isSwiping, viewModel.libraryState == .ready, !viewModel.openVisibleGroups.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(viewModel.allSuggestedSelected ? "Deselect All" : "Select All") {
                            withAnimation(DS.Motion.standard) { viewModel.toggleAll() }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(DS.Palette.accentInk)
                        .contentTransition(.interpolate)
                    }
                }
                if canSwipe {
                    ToolbarItem(placement: .topBarTrailing) {
                        DSViewModeToggle(mode: $viewMode)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: DS.Spacing.xxs) {
                    if !isSwiping, viewModel.libraryState == .ready, !viewModel.deletablePhotos.isEmpty {
                        deleteBar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if let tour, showsTourContinue {
                        tourContinue(tour)
                            .transition(.opacity)
                    }
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.8), value: isSwiping || viewModel.deletablePhotos.isEmpty)
            .animation(DS.Motion.standard, value: viewMode)
            // Swipes have their own haptics.
            .sensoryFeedback(.selection, trigger: isSwiping ? nil : viewModel.selection) { old, new in
                old != nil && new != nil
            }
            .swipeModeTip(isEligible: canSwipe && viewMode == .grid, swatch: .lagoon, mode: viewMode)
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
            .fullScreenCover(item: $paywall) { source in
                PaywallView(
                    source: source,
                    unsortedCount: source == .similarDelete ? viewModel.deletablePhotos.count : viewModel.lockedSummary(for: viewModel.tab).photos
                )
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

        case .ready where isSwiping:
            swipeContent

        case .ready:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DS.Spacing.xl) {
                    VStack(alignment: .leading, spacing: DS.Spacing.m) {
                        header
                            .dsAppear(index: 0)
                        tabs
                            .dsAppear(index: 1)
                        tabNote
                            .dsAppear(index: 2)
                    }
                    .padding(.horizontal, DS.Spacing.screen)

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
                                paywall = .similar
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
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.scan() }
        }
    }

    // MARK: Swipes

    /// The try-out keeps to the grid it teaches.
    private var canSwipe: Bool {
        tour == nil && viewModel.libraryState == .ready && !viewModel.isEmpty
    }

    private var isSwiping: Bool { viewMode == .swipe && canSwipe }

    private var swipeKey: String { "similar-\(viewModel.tab.title)" }

    private var swipeSource: SwipeReviewSource {
        SwipeReviewSource(key: swipeKey, revision: viewModel.swipeRevision, allowance: viewModel.quota.allowance)
    }

    private var swipeContent: some View {
        SelectionSwipeView(
            session: swipeSession,
            source: swipeSource,
            items: { viewModel.swipeItems },
            style: .review,
            picks: .left,
            isSelected: { viewModel.selection.contains($0.photo.id) },
            setSelected: { item, isOn in viewModel.setSelected(item, isOn) },
            load: { item, pixels in
                let size = DS.Format.bytes(item.photo.bytes)
                let subtitle = item.group.kind == .duplicate
                    ? String(localized: "Copy · \(size)")
                    : String(localized: "Similar shot · \(size)")
                return await .asset(item.photo.asset, pixels: pixels, subtitle: subtitle)
            },
            caption: { item, direction in
                direction == .left ? "−\(DS.Format.bytes(item.photo.bytes))" : nil
            },
            vault: .asset { viewModel.forgetHidden($0.id) },
            accessory: { item, _ in
                if let best = item.group.best {
                    SimilarBestPeek(photo: best, reason: item.group.reason)
                }
            },
            finish: { swipeFinish }
        )
    }

    private var swipeFinish: some View {
        let photos = viewModel.deletablePhotos
        let bytes = viewModel.deletableBytes
        let locked = viewModel.lockedSummary(for: viewModel.tab)
        let next = viewModel.nextTab

        return SwipeReviewFinish(
            mode: .similarPhotos,
            title: String(localized: "\(viewModel.tab.title): all sorted"),
            message: photos.isEmpty
                ? String(localized: "The best shots stay, and so does everything else")
                : String(localized: "Delete \(photos.count) photos · \(DS.Format.bytes(bytes)). The best shots stay"),
            onUndo: swipeSession.canUndo ? { undoLastSwipe() } : nil,
            onRestart: { swipeSession.restart() },
            onGrid: { viewMode = .grid }
        ) {
            if !photos.isEmpty {
                Button {
                    deleteSelected()
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        if viewModel.deletingID != nil {
                            ProgressView().tint(DS.Swatch.delete.onFill)
                        } else {
                            ProActionIcon()
                        }
                        Text("Delete \(photos.count) photos")
                    }
                }
                .buttonStyle(.dsDestructive)
                .disabled(viewModel.deletingID != nil)
            } else if let next {
                Button {
                    DSHaptics.shared.play(.deal)
                    withAnimation(DS.Motion.standard) { viewModel.tab = next }
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Text("Next: \(next.title.lowercased())")
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle())
            } else if !locked.isEmpty {
                Button {
                    DSHaptics.shared.play(.tap)
                    paywall = .similar
                } label: {
                    Text("\(locked.groups) more groups with Premium")
                }
                .buttonStyle(DSPrimaryButtonStyle())
            }
        }
    }

    /// Free users see every group and pick freely; deleting is Premium's.
    private func deleteSelected() {
        ProGate.run(.similarDelete, paywall: $paywall) {
            Task { await viewModel.deleteSelected() }
        }
    }

    /// The finish screen's «Вернуть последнее»: the card comes back on top.
    private func undoLastSwipe() {
        guard let step = swipeSession.popLast() else { return }
        viewModel.setSelected(step.item, step.wasSelected)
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
                ProGate.run(.similarDelete, paywall: $paywall) {
                    Task { await viewModel.delete(group) }
                }
            }
        )
    }

    // MARK: Header

    private var header: some View {
        let groups = viewModel.openVisibleGroups
        let photos = viewModel.photoCount(for: viewModel.tab)
        let reviewed = viewModel.reviewedCount(for: viewModel.tab)
        let bytes = viewModel.selectedBytes
        return VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(alignment: .center, spacing: DS.Spacing.s) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("You can free up")
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Swatch.lagoon.onFill.opacity(0.85))
                    Text(DS.Format.bytes(bytes))
                        .dsFont(DS.Typography.display)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(bytes)))
                        .foregroundStyle(DS.Swatch.lagoon.onFill)
                    Text("\(groups.count) groups · \(photos) photos")
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(DS.Swatch.lagoon.onFill.opacity(0.85))
                }
                .animation(.snappy, value: bytes)
                Spacer(minLength: 0)
                ModeIllustration(mode: .similarPhotos, size: 92)
            }

            if !groups.isEmpty {
                ReviewProgress(reviewed: reviewed, total: groups.count, isRefreshing: viewModel.isRefreshing)
                    .padding(.trailing, DS.Spacing.xs)
            }
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.m)
        .dsTile(.lagoon, radius: DS.Radius.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You can free up \(DS.Format.bytes(bytes)), \(groups.count) groups, \(photos) photos, \(reviewed) of \(groups.count) reviewed")
    }

    private var tabs: some View {
        DSSegmentedPicker(selection: $viewModel.tab, options: SimilarViewModel.Tab.allCases) { tab, isSelected in
            HStack(spacing: 6) {
                Text(tab.title)
                    .dsFont(DS.Typography.button)
                Text("\(viewModel.groups(for: tab).count)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background {
                        Capsule().fill(isSelected ? DS.Palette.textOnColor.opacity(0.22) : DS.Palette.surface)
                    }
            }
        }
    }

    private var tabNote: some View {
        let isDuplicates = viewModel.tab == .duplicates
        return HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphBadge(glyph: isDuplicates ? .copies : .sparkle, swatch: isDuplicates ? .lagoon : .gold, size: 36)
            Text(isDuplicates
                 ? "The same photo saved more than once. We keep the best copy, and you can delete the rest all at once or group by group."
                 : "Bursts and nearly identical shots. We've marked the best one, so check each group and delete the rest. Your progress is saved.")
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .id(viewModel.tab)
        .transition(.opacity)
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

// MARK: - Review progress

/// «Проверено 3 из 12» with a thin bar, inside the lagoon header tile.
struct ReviewProgress: View {
    let reviewed: Int
    let total: Int
    let isRefreshing: Bool

    private var share: Double { total > 0 ? Double(reviewed) / Double(total) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: DS.Spacing.xs) {
                Text("\(reviewed) of \(total) reviewed")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(reviewed)))
                Spacer(minLength: 0)
                if isRefreshing {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(DS.Swatch.lagoon.onFill)
                    Text("Looking for new ones")
                        .transition(.opacity)
                }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(DS.Swatch.lagoon.onFill)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // Track: the on-fill color, faint, over the lagoon tile.
                    Capsule().fill(DS.Swatch.lagoon.onFill.opacity(0.25))
                    Capsule()
                        .fill(DS.Swatch.lagoon.onFill)
                        .frame(width: max(share > 0 ? 6 : 0, geo.size.width * share))
                }
            }
            .frame(height: 6)
        }
        .animation(DS.Motion.standard, value: reviewed)
        .animation(DS.Motion.standard, value: isRefreshing)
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

// MARK: - Best peek

/// The group's keeper in the corner of a swipe card — what the photo on the card is up against.
private struct SimilarBestPeek: View {
    let photo: SimilarPhoto
    let reason: BestReason

    var body: some View {
        VStack(spacing: 5) {
            VideoThumbnail(asset: photo.asset, pixelSide: 260)
                .frame(width: 66, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                        .strokeBorder(DS.Palette.textOnColor, lineWidth: DS.Line.emphasis)
                }

            HStack(spacing: 3) {
                Image(systemName: "star.fill")
                    .font(.system(size: 8, weight: .black))
                    .foregroundStyle(DS.Swatch.gold.fill)
                Text("Best")
            }
            .font(.system(size: 10, weight: .heavy, design: .rounded))
            .foregroundStyle(DS.Palette.textOnColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(DS.Palette.scrim))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Best in group: \(reason.title.lowercased())")
    }
}
