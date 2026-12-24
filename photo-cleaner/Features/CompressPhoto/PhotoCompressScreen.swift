import Photos
import SwiftUI

/// "Сжать фото" and "Live в обычные", step 1: pick photos — biggest win first — then go to setup.
struct PhotoCompressScreen: View {
    @State private var viewModel: PhotoCompressViewModel

    /// A run started here that's still going (or unseen) opens straight on its progress.
    init(goal: PhotoCompressViewModel.Goal = .compress) {
        let job = BackgroundJobs.shared.job(PhotoCompressViewModel.self) { $0.ownsLibrary && $0.goal == goal }
        _viewModel = State(initialValue: job ?? PhotoCompressViewModel(goal: goal))
        _showsSetup = State(initialValue: job != nil)
    }
    @State private var showsSetup: Bool
    @State private var viewMode: DSViewMode = .grid
    @State private var isMenuOpen = false
    @State private var swipeSession = SwipeReviewSession<LibraryPhoto>()

    private var mode: AppMode { viewModel.goal.mode }
    private var removesLive: Bool { viewModel.goal == .removeLive }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .swipeReviewBackground(isSwiping)
            .navigationTitle(mode.title)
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
                                swatch: mode.swatch,
                                accessibilityPrefix: String(localized: "Photo ")
                            )
                        }
                    }
                    if !viewModel.selection.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            SwipeCompressCounter(
                                count: viewModel.selection.count, media: .photos, swatch: mode.swatch, tint: mode.tint,
                                removesLive: removesLive, action: openSetup
                            )
                        }
                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    }
                } else if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        // An icon keeps its width, so the title stays centered when it flips.
                        Button {
                            withAnimation(DS.Motion.standard) { viewModel.toggleSelectAll() }
                        } label: {
                            Image(systemName: viewModel.allVisibleSelected ? "checkmark.circle.fill" : "checkmark.circle")
                                .fontWeight(.semibold)
                                .foregroundStyle(DS.Palette.accentInk)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .accessibilityLabel(viewModel.allVisibleSelected ? Text("Deselect All") : Text("Select All"))
                    }
                }
                if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        // Grid ⇄ swipe lives in «…».
                        DSMoreButton(isOpen: isMenuOpen) {
                            withAnimation(DS.Motion.standard) { isMenuOpen.toggle() }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !isSwiping, !viewModel.selection.isEmpty {
                    selectionBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.8), value: viewModel.selection.isEmpty)
            .animation(DS.Motion.standard, value: viewMode)
            .overlay(alignment: .topTrailing) {
                if viewModel.libraryState == .ready {
                    DSActionMenuLayer(isOpen: $isMenuOpen) {
                        DSViewModeMenuRow(mode: $viewMode, swatch: mode.swatch)
                    }
                }
            }
            // Swipes have their own haptics.
            .sensoryFeedback(.selection, trigger: isSwiping ? nil : viewModel.selection) { old, new in
                old != nil && new != nil
            }
            .swipeModeTip(isEligible: viewModel.libraryState == .ready && viewMode == .grid, swatch: mode.swatch, mode: viewMode)
            .navigationDestination(isPresented: $showsSetup) {
                PhotoCompressFlowScreen(viewModel: viewModel)
            }
            .task { await viewModel.load() }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.libraryState {
        case .loading:
            scanning

        case .denied:
            DSEmptyState(
                systemName: "photo.badge.exclamationmark",
                tint: mode.tint,
                title: String(localized: "Photo access needed"),
                message: removesLive
                    ? String(localized: "Allow full access to your library in Settings to turn Live Photos into regular ones")
                    : String(localized: "Allow full access to your library in Settings to compress photos")
            ) {
                Button("Open Settings", action: viewModel.openSettings)
                    .buttonStyle(DSPrimaryButtonStyle())
            }

        case .empty where removesLive:
            DSEmptyState(
                systemName: "livephoto",
                tint: mode.tint,
                title: String(localized: "No Live Photos"),
                message: String(localized: "When Live Photos show up in your library, you can turn them into regular ones here")
            )

        case .empty:
            DSEmptyState(
                systemName: "photo.on.rectangle",
                tint: DS.Palette.Tint.sky,
                title: String(localized: "Nothing to compress"),
                message: String(localized: "When photos show up in your library, you can compress them here")
            )

        case .ready where viewMode == .swipe:
            swipeContent

        case .ready:
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.l) {
                    header
                        .dsAppear(index: 0)

                    if viewModel.availableFilters.count > 1 {
                        DSSegmentedPicker(
                            selection: $viewModel.filter,
                            options: viewModel.availableFilters,
                            swatch: .sky
                        ) { filter, _ in
                            Text(filter.title)
                                .dsFont(DS.Typography.button)
                        }
                        .dsAppear(index: 1)
                    }

                    LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                        ForEach(viewModel.visiblePhotos) { photo in
                            Button {
                                viewModel.toggle(photo)
                            } label: {
                                PhotoGridCell(photo: photo, isSelected: viewModel.selection.contains(photo.id), showsLiveSavings: removesLive)
                            }
                            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
                            .accessibilityLabel(accessibilityLabel(for: photo))
                            .accessibilityAddTraits(viewModel.selection.contains(photo.id) ? .isSelected : [])
                        }
                    }
                    .animation(DS.Motion.standard, value: viewModel.filter)
                    .dsAppear(index: 2)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xl)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.reload() }
        }
    }

    private func accessibilityLabel(for photo: LibraryPhoto) -> String {
        var parts = [photo.isLive ? "Live Photo" : (photo.isScreenshot ? String(localized: "Screenshot") : String(localized: "Photo"))]
        if removesLive {
            parts.append(String(localized: "Frees up \(DS.Format.bytes(photo.liveSavings))"))
        } else {
            parts.append(DS.Format.bytes(photo.bytes))
            parts.append(DS.Format.megapixels(photo.megapixels))
        }
        return parts.joined(separator: ", ")
    }

    private func openSetup() {
        viewModel.prepareSetup()
        showsSetup = true
    }

    // MARK: Swipes

    private var isSwiping: Bool { viewMode == .swipe && viewModel.libraryState == .ready }

    private var swipeKey: String { "\(mode.rawValue)-\(viewModel.filter.title)" }

    private var swipeSource: SwipeReviewSource {
        SwipeReviewSource(key: swipeKey, revision: viewModel.swipeRevision)
    }

    private var swipeContent: some View {
        SelectionSwipeView(
            session: swipeSession,
            source: swipeSource,
            items: { viewModel.visiblePhotos },
            style: removesLive ? .removeLive(mode.swatch) : .compress(mode.swatch, media: .photos),
            picks: .right,
            isSelected: { viewModel.selection.contains($0.id) },
            setSelected: { photo, isOn in
                if viewModel.selection.contains(photo.id) != isOn { viewModel.toggle(photo) }
            },
            load: { photo, pixels in
                var meta = [DS.Format.bytes(photo.bytes), DS.Format.megapixels(photo.megapixels)]
                if photo.isLive { meta.insert("Live Photo", at: 0) } else if photo.isScreenshot { meta.insert(String(localized: "Screenshot"), at: 0) }
                return await .asset(photo.asset, pixels: pixels, subtitle: meta.joined(separator: " · "))
            },
            caption: { photo, direction in
                guard direction == .right else { return nil }
                let saved = photo.bytes - viewModel.estimatedBytes(for: photo)
                if removesLive { return "−\(DS.Format.bytes(saved))" }
                return saved > 0 ? "≈ −\(DS.Format.bytes(saved))" : String(localized: "Already small")
            },
            vault: .asset { viewModel.forgetHidden($0.id) },
            finish: { swipeFinish }
        )
    }

    private var swipeFinish: some View {
        let count = viewModel.selection.count
        return SwipeReviewFinish(
            mode: mode,
            title: String(localized: "You've seen all your photos"),
            message: count == 0
                ? (removesLive ? String(localized: "Nothing selected") : String(localized: "Nothing selected for compression"))
                : String(localized: "\(count) photos selected · \(DS.Format.bytes(removesLive ? viewModel.selectedLiveSavings : viewModel.selectedBytes))"),
            onUndo: swipeSession.canUndo ? { undoLastSwipe() } : nil,
            onRestart: { swipeSession.restart() },
            onGrid: { viewMode = .grid }
        ) {
            if count > 0 {
                Button(action: openSetup) {
                    HStack(spacing: DS.Spacing.xs) {
                        DSGlyphView(glyph: removesLive ? .live : .squeeze, size: 20, weight: 0.11, color: DS.Palette.onAccent)
                        Text(removesLive ? "Remove Live from \(count) photos" : "Compress \(count) photos")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle())
            }
        }
    }

    private func undoLastSwipe() {
        guard let step = swipeSession.popLast(),
              viewModel.selection.contains(step.item.id) != step.wasSelected else { return }
        viewModel.toggle(step.item)
    }

    // MARK: Scanning

    private var scanning: some View {
        let progress = viewModel.scanProgress
        let share = progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0

        return VStack(spacing: DS.Spacing.l) {
            DSProgressRing(progress: share, swatch: mode.swatch, lineWidth: 10) {
                ModeIllustration(mode: mode, size: 72, ground: .surface)
            }
            .frame(width: 128, height: 128)

            VStack(spacing: DS.Spacing.xxs) {
                Text("Weighing your photos")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(progress.total > 0
                     ? "\(progress.done) of \(progress.total)"
                     : "Reading your library…")
                    .dsFont(DS.Typography.callout)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .animation(.smooth, value: progress.done)
        .accessibilityElement(children: .combine)
    }

    // MARK: Header

    private var header: some View {
        let bytes = removesLive ? viewModel.totalLiveSavings : viewModel.totalBytes
        return HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(removesLive ? "You can free up" : "Photos take up")
                    .dsFont(DS.Typography.overline)
                    .foregroundStyle(mode.swatch.onFill.opacity(0.85))
                Text(DS.Format.bytes(bytes))
                    .dsFont(DS.Typography.display)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(bytes)))
                    .foregroundStyle(mode.swatch.onFill)
                Text(removesLive ? "\(viewModel.photos.count) Live Photos" : "\(viewModel.photos.count) photos · largest first")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(mode.swatch.onFill.opacity(0.85))
            }
            Spacer(minLength: 0)
            ModeIllustration(mode: mode, size: 104)
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.m)
        .dsTile(mode.swatch, radius: DS.Radius.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(removesLive
            ? Text(verbatim: [String(localized: "You can free up \(DS.Format.bytes(bytes))"), String(localized: "\(viewModel.photos.count) Live Photos")].joined(separator: ", "))
            : Text("Photos take up \(DS.Format.bytes(bytes)), \(viewModel.photos.count) photos"))
    }

    // MARK: Selection bar

    private var selectedFigure: Int64 { removesLive ? viewModel.selectedLiveSavings : viewModel.selectedBytes }

    private var selectionBar: some View {
        HStack(spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.selection.count) photos")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.selection.count)))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(removesLive ? String(localized: "Frees up \(DS.Format.bytes(selectedFigure))") : DS.Format.bytes(selectedFigure))
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(selectedFigure)))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .animation(.snappy, value: viewModel.selection)

            Spacer(minLength: DS.Spacing.xs)

            Button(action: openSetup) {
                HStack(spacing: DS.Spacing.xs) {
                    Text("Next")
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
            .fixedSize()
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

// MARK: - Grid cell

/// Thumbnail with size, format / Live badges and a selection mark.
struct PhotoGridCell: View {
    let photo: LibraryPhoto
    let isSelected: Bool
    /// All of them are Live: show what each one frees instead of its size and badge.
    var showsLiveSavings = false

    var body: some View {
        Color.clear
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay { VideoThumbnail(asset: photo.asset) }
            .overlay(alignment: .bottom) { footer }
            .overlay(alignment: .topLeading) { badge }
            .overlay(alignment: .topTrailing) {
                DSSelectionCheck(isOn: isSelected, size: 24)
                    .padding(6)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(DS.Palette.accent, lineWidth: 3)
                    .opacity(isSelected ? 1 : 0)
            }
            .scaleEffect(isSelected ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.68), value: isSelected)
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
    }

    private var footer: some View {
        HStack(spacing: DS.Spacing.xxs) {
            if !showsLiveSavings {
                Text(DS.Format.megapixels(photo.megapixels))
                    .opacity(0.85)
            }
            Spacer(minLength: 2)
            Text(showsLiveSavings ? "−\(DS.Format.bytes(photo.liveSavings))" : DS.Format.bytes(photo.bytes))
                .fontWeight(.bold)
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(DS.Palette.textOnColor)
        .padding(.horizontal, DS.Spacing.xs)
        .padding(.vertical, 5)
        .background(DS.Palette.scrim)
    }

    @ViewBuilder
    private var badge: some View {
        if !showsLiveSavings, photo.isLive || photo.format.badge != nil {
            HStack(spacing: 3) {
                if photo.isLive {
                    DSGlyphView(glyph: .live, size: 11, weight: 0.12, color: DS.Palette.textOnColor)
                }
                Text(photo.isLive ? "LIVE" : photo.format.badge ?? "")
            }
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.4)
            .foregroundStyle(DS.Palette.textOnColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(Capsule().fill(DS.Palette.scrim))
            .padding(6)
        }
    }
}

#Preview {
    NavigationStack { PhotoCompressScreen() }
}
