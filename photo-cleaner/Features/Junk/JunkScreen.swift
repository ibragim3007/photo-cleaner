import SwiftUI

/// «Мусорные фото»: blurry, dark and empty shots, all pre-selected.
/// The user unticks what to keep and deletes the rest of a tab in one go.
struct JunkScreen: View {
    @State private var viewModel = JunkViewModel.shared
    @State private var viewMode: DSViewMode = .grid
    @State private var isMenuOpen = false
    @State private var swipeSession = SwipeReviewSession<JunkPhoto>()
    @State private var paywall: PaywallSource?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .swipeReviewBackground(isSwiping)
            .navigationTitle(AppMode.junkPhotos.title)
            .navigationBarTitleDisplayMode(.inline)
            // Card swipes must never pop the screen; the back button still works.
            .disablesSwipeBack(isSwiping)
            .toolbar {
                if isSwiping, swipeSession.source == swipeSource, swipeSession.done < swipeSession.total {
                    ToolbarItem(placement: .principal) {
                        SwipeCountHeader(
                            position: swipeSession.done + 1,
                            total: swipeSession.total,
                            done: swipeSession.done,
                            swatch: .amber,
                            accessibilityPrefix: String(localized: "\(viewModel.tab.title), photo ")
                        )
                    }
                }
                if !isSwiping, viewModel.libraryState == .ready, !viewModel.visiblePhotos.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        // An icon keeps its width, so the title stays centered when it flips.
                        Button {
                            withAnimation(DS.Motion.standard) { viewModel.toggleAll() }
                        } label: {
                            Image(systemName: viewModel.allSelected ? "checkmark.circle.fill" : "checkmark.circle")
                                .fontWeight(.semibold)
                                .foregroundStyle(DS.Palette.Tint.amber)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .accessibilityLabel(viewModel.allSelected ? Text("Deselect All") : Text("Select All"))
                    }
                }
                if hasPhotos {
                    ToolbarItem(placement: .topBarTrailing) {
                        // Grid ⇄ swipe lives in «…».
                        DSMoreButton(isOpen: isMenuOpen) {
                            withAnimation(DS.Motion.standard) { isMenuOpen.toggle() }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !isSwiping, viewModel.libraryState == .ready, !viewModel.selectedInTab.isEmpty {
                    deleteBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.8), value: isSwiping || viewModel.selectedInTab.isEmpty)
            .animation(DS.Motion.standard, value: viewMode)
            .overlay(alignment: .topTrailing) {
                if hasPhotos {
                    DSActionMenuLayer(isOpen: $isMenuOpen) {
                        DSViewModeMenuRow(mode: $viewMode, swatch: .amber)
                    }
                }
            }
            // Swipes have their own haptics.
            .sensoryFeedback(.selection, trigger: isSwiping ? nil : viewModel.selection) { old, new in
                old != nil && new != nil
            }
            .swipeModeTip(isEligible: hasPhotos && viewMode == .grid, swatch: .amber, mode: viewMode)
            .dsToast($viewModel.toast)
            .fullScreenCover(item: $paywall) { source in
                PaywallView(source: source, subject: PaywallSubject(photos: viewModel.selectedInTab.map(\.card)))
            }
            .task { await viewModel.load() }
            // The scan keeps going without the screen — the snackbar takes over.
            .showsBackgroundJob(viewModel)
            .onDisappear { viewModel.toast = nil }
    }

    private var hasPhotos: Bool { viewModel.libraryState == .ready && !viewModel.isEmpty }
    private var isSwiping: Bool { viewMode == .swipe && hasPhotos }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.libraryState {
        case .loading:
            JunkScanningView(progress: viewModel.progress, waitingBehind: viewModel.waitingBehind)

        case .denied:
            DSEmptyState(
                systemName: "photo.badge.exclamationmark",
                tint: DS.Palette.Tint.amber,
                title: String(localized: "Photo access needed"),
                message: String(localized: "Allow full access to your library in Settings to find bad shots")
            ) {
                Button("Open Settings", action: viewModel.openSettings)
                    .buttonStyle(DSPrimaryButtonStyle())
            }

        case .stalled:
            DSEmptyState(
                systemName: "exclamationmark.arrow.circlepath",
                tint: DS.Palette.Tint.amber,
                title: String(localized: "The check didn't finish"),
                message: String(localized: "It took too long, so we stopped it. Your photos are untouched")
            ) {
                Button("Try Again") {
                    Task { await viewModel.scan() }
                }
                .buttonStyle(DSPrimaryButtonStyle())
            }

        // Nothing found last time, but new photos are being checked: too early to say it's clean.
        case .ready where viewModel.isEmpty && viewModel.isRefreshing:
            JunkScanningView(progress: viewModel.progress, waitingBehind: viewModel.waitingBehind, isRecheck: true)

        case .ready where viewModel.isEmpty:
            DSEmptyState(
                systemName: "sparkles",
                tint: DS.Palette.Tint.amber,
                title: String(localized: "No junk found"),
                message: String(localized: "No blurry, dark or accidental shots found. Your library is in good shape")
            ) {
                VStack(spacing: DS.Spacing.s) {
                    NextModeButton(from: .junkPhotos)
                    Button("Check Again") {
                        Task { await viewModel.scan() }
                    }
                    .buttonStyle(.dsSecondary)
                }
            }

        case .ready where viewMode == .swipe:
            swipeContent

        case .ready:
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.l) {
                    VStack(alignment: .leading, spacing: DS.Spacing.m) {
                        header.dsAppear(index: 0)
                        tabs.dsAppear(index: 1)
                        tabNote.dsAppear(index: 2)
                    }

                    let photos = viewModel.visiblePhotos
                    if photos.isEmpty {
                        DSEmptyState(
                            systemName: "checkmark.seal",
                            tint: DS.Palette.Tint.amber,
                            title: String(localized: "Nothing here"),
                            message: String(localized: "Everything in this category is sorted")
                        )
                        .padding(.top, DS.Spacing.xl)
                    } else {
                        LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                            ForEach(photos) { photo in
                                card(photo)
                                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                            }
                        }
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xl)
                .animation(DS.Motion.standard, value: viewModel.tab)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.scan() }
        }
    }

    // MARK: Swipes

    private var swipeKey: String { "junk-\(viewModel.tab.rawValue)" }

    private var swipeSource: SwipeReviewSource {
        SwipeReviewSource(key: swipeKey, revision: viewModel.swipeRevision)
    }

    private var swipeContent: some View {
        SelectionSwipeView(
            session: swipeSession,
            source: swipeSource,
            items: { viewModel.visiblePhotos },
            style: .review,
            picks: .left,
            isSelected: { viewModel.selection.contains($0.id) },
            setSelected: { photo, isOn in viewModel.setSelected(photo, isOn) },
            load: { photo, pixels in
                await .asset(photo.asset, pixels: pixels, subtitle: "\(photo.category.photoLabel) · \(DS.Format.bytes(photo.bytes))")
            },
            caption: { photo, direction in
                direction == .left ? "−\(DS.Format.bytes(photo.bytes))" : nil
            },
            vault: .asset { viewModel.forgetHidden($0.id) },
            finish: { swipeFinish }
        )
    }

    private var swipeFinish: some View {
        let selected = viewModel.selectedInTab
        let kept = viewModel.visiblePhotos.count - selected.count
        let bytes = viewModel.selectedBytes
        let next = viewModel.nextTab

        let message = switch (selected.isEmpty, kept > 0) {
        case (false, true): String(localized: "Delete \(selected.count) · \(DS.Format.bytes(bytes)), keep \(kept)")
        case (false, false): String(localized: "Delete \(selected.count) · \(DS.Format.bytes(bytes))")
        case (true, _): String(localized: "All photos stay")
        }

        return SwipeReviewFinish(
            mode: .junkPhotos,
            title: String(localized: "\(viewModel.tab.title): all sorted"),
            message: message,
            onUndo: swipeSession.canUndo ? { undoLastSwipe() } : nil,
            onRestart: { swipeSession.restart() },
            onGrid: { viewMode = .grid }
        ) {
            if !selected.isEmpty {
                Button(action: deleteSelected) {
                    HStack(spacing: DS.Spacing.xs) {
                        if viewModel.isDeleting {
                            ProgressView().tint(DS.Swatch.delete.onFill)
                        } else {
                            ProActionIcon()
                        }
                        Text("Delete \(selected.count) photos")
                    }
                }
                .buttonStyle(.dsDestructive)
                .disabled(viewModel.isDeleting)
            } else if let next {
                Button {
                    DSHaptics.shared.play(.deal)
                    withAnimation(DS.Motion.standard) { viewModel.tab = next }
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Text("Next: \(next.title.lowercased()) · \(viewModel.photos(in: next).count)")
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle())
            }
        }
    }

    /// Free users see and pick everything; deleting it is Premium's.
    private func deleteSelected() {
        ProGate.run(.junkDelete, paywall: $paywall) {
            Task { await viewModel.deleteSelected() }
        }
    }

    /// The finish screen's «Вернуть последнее»: the card comes back on top.
    private func undoLastSwipe() {
        guard let step = swipeSession.popLast() else { return }
        viewModel.setSelected(step.item, step.wasSelected)
    }

    private func card(_ photo: JunkPhoto) -> some View {
        let isSelected = viewModel.selection.contains(photo.id)
        return Button { viewModel.toggle(photo) } label: {
            SimilarPhotoCard(photo: photo.card, isSelected: isSelected, best: nil)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .accessibilityLabel("\(photo.category.photoLabel), \(DS.Format.bytes(photo.bytes))")
        .accessibilityValue(isSelected ? Text("Will be deleted") : Text("Will stay"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button(isSelected ? "Don't Delete" : "Delete", systemImage: isSelected ? "arrow.uturn.backward" : "trash",
                   role: isSelected ? nil : .destructive) { viewModel.toggle(photo) }
            Button("Keep Forever", systemImage: "checkmark.circle") { viewModel.keep(photo) }
        } preview: {
            SimilarPhotoPreview(photo: photo.card)
        }
    }

    // MARK: Header

    private var header: some View {
        let bytes = viewModel.totalSelectedBytes
        let count = viewModel.photos.count
        return HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("You can free up")
                    .dsFont(DS.Typography.overline)
                    .foregroundStyle(DS.Swatch.amber.onFill)
                Text(DS.Format.bytes(bytes))
                    .dsFont(DS.Typography.display)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(bytes)))
                    .foregroundStyle(DS.Swatch.amber.onFill)
                HStack(spacing: DS.Spacing.xs) {
                    Text("\(count) bad shots")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    if viewModel.isRefreshing {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(DS.Swatch.amber.onFill)
                    }
                }
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Swatch.amber.onFill)
            }
            .animation(.snappy, value: bytes)
            Spacer(minLength: 0)
            ModeIllustration(mode: .junkPhotos, size: 92)
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.m)
        .dsTile(.amber, radius: DS.Radius.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You can free up \(DS.Format.bytes(bytes)), \(count) bad shots")
    }

    private var tabs: some View {
        DSSegmentedPicker(selection: $viewModel.tab, options: JunkCategory.allCases, swatch: .amber) { category, isSelected in
            HStack(spacing: 5) {
                Text(category.title)
                    .dsFont(DS.Typography.button)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(viewModel.photos(in: category).count)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(isSelected ? DS.Swatch.amber.ink : DS.Palette.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(DS.Palette.surface))
            }
        }
    }

    private var tabNote: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphView(glyph: glyph(for: viewModel.tab), size: 18, weight: 0.1, color: DS.Swatch.amber.ink)
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                        .fill(DS.Swatch.amber.soft)
                )
            Text(viewModel.tab.note)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .id(viewModel.tab)
        .transition(.opacity)
    }

    private func glyph(for category: JunkCategory) -> DSGlyph {
        switch category {
        case .blurry: .frame
        case .dark: .gridSpot
        case .empty: .feather
        }
    }

    // MARK: Delete bar

    private var deleteBar: some View {
        let count = viewModel.selectedInTab.count
        let bytes = viewModel.selectedBytes
        return HStack(spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count) photos")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("\(DS.Format.bytes(bytes)) · \(viewModel.tab.title.lowercased())")
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(bytes)))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .animation(.snappy, value: viewModel.selection)

            Spacer(minLength: DS.Spacing.xs)

            Button(action: deleteSelected) {
                HStack(spacing: DS.Spacing.xs) {
                    if viewModel.isDeleting {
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
            .disabled(viewModel.isDeleting)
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

// MARK: - Scanning

struct JunkScanningView: View {
    let progress: JunkScanProgress
    /// Still in line behind a compression or another scan: what it waits for, in the genitive.
    var waitingBehind: String? = nil
    /// The library was checked before; only what's new since is looked at.
    var isRecheck = false

    private var title: String {
        if waitingBehind != nil { return String(localized: "Queued") }
        if isRecheck { return String(localized: "Checking new photos") }
        return switch progress.phase {
        case .reading: String(localized: "Reading your library")
        case .analyzing: String(localized: "Looking for bad shots")
        case .checking: String(localized: "Double-checking blurry shots")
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
            DSProgressRing(progress: progress.overall, swatch: .amber, lineWidth: 10) {
                ModeIllustration(mode: .junkPhotos, size: 72, ground: .surface)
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
                DSGlyphView(glyph: .shield, size: 16, weight: 0.1, color: DS.Palette.Tint.amber)
                Text("Photos never leave your iPhone")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, 6)
            .background(Capsule().fill(DS.Palette.surfaceMuted))
            .padding(.top, DS.Spacing.xs)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { JunkScreen() }
}
