import Photos
import SwiftUI

/// "Сжать фото", step 1: pick photos — heaviest first — then go to setup.
struct PhotoCompressScreen: View {
    @State private var viewModel: PhotoCompressViewModel

    /// A run started here that's still going (or unseen) opens straight on its progress.
    init() {
        let job = BackgroundJobs.shared.job(PhotoCompressViewModel.self) { $0.ownsLibrary }
        _viewModel = State(initialValue: job ?? PhotoCompressViewModel())
        _showsSetup = State(initialValue: job != nil)
    }
    @State private var showsSetup: Bool
    @State private var viewMode: DSViewMode = .grid
    @State private var swipeSession = SwipeReviewSession()

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .swipeReviewBackground(isSwiping)
            .navigationTitle(AppMode.compressPhotos.title)
            .navigationBarTitleDisplayMode(.inline)
            // Card swipes must never pop the screen; the back button still works.
            .disablesSwipeBack(isSwiping)
            .toolbar {
                if isSwiping {
                    if swipeProgress.done < swipeProgress.total {
                        ToolbarItem(placement: .principal) {
                            SwipeCountHeader(
                                position: min(swipeProgress.done + 1, swipeProgress.total),
                                total: swipeProgress.total,
                                done: swipeProgress.done,
                                swatch: .sky,
                                accessibilityPrefix: "Фото "
                            )
                        }
                    }
                    if !viewModel.selection.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            SwipeCompressCounter(count: viewModel.selection.count, noun: "фото", swatch: .sky, tint: DS.Palette.Tint.sky, action: openSetup)
                        }
                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    }
                } else if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(viewModel.allVisibleSelected ? "Снять" : "Все") {
                            withAnimation(DS.Motion.standard) { viewModel.toggleSelectAll() }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(DS.Palette.Tint.sky)
                        .contentTransition(.interpolate)
                    }
                }
                if viewModel.libraryState == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        DSViewModeToggle(mode: $viewMode, swatch: .sky)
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
            // Swipes have their own haptics.
            .sensoryFeedback(.selection, trigger: viewModel.selection) { _, _ in !isSwiping }
            .swipeModeTip(isEligible: viewModel.libraryState == .ready && viewMode == .grid, swatch: .sky, mode: viewMode)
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
                tint: DS.Palette.Tint.sky,
                title: "Нужен доступ к фото",
                message: "Разрешите полный доступ к медиатеке в настройках, чтобы сжимать фото"
            ) {
                Button("Открыть настройки", action: viewModel.openSettings)
                    .buttonStyle(DSPrimaryButtonStyle(swatch: .sky))
            }

        case .empty:
            DSEmptyState(
                systemName: "photo.on.rectangle",
                tint: DS.Palette.Tint.sky,
                title: "Сжимать нечего",
                message: "Когда в медиатеке появятся фото, их можно будет сжать здесь"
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
                                PhotoGridCell(photo: photo, isSelected: viewModel.selection.contains(photo.id))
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
        var parts = [photo.isLive ? "Live Photo" : (photo.isScreenshot ? "Скриншот" : "Фото")]
        parts.append(DS.Format.bytes(photo.bytes))
        parts.append(DS.Format.megapixels(photo.megapixels))
        return parts.joined(separator: ", ")
    }

    private func openSetup() {
        viewModel.prepareSetup()
        showsSetup = true
    }

    // MARK: Swipes

    private var isSwiping: Bool { viewMode == .swipe && viewModel.libraryState == .ready }

    private var swipeKey: String { "compress-photo-\(viewModel.filter.title)" }

    private var swipeProgress: (done: Int, total: Int) {
        let live = Set(viewModel.visiblePhotos.map(\.id))
        guard swipeSession.isDealt(for: swipeKey) else { return (0, live.count) }
        return (max(0, live.count - swipeSession.remaining(in: live).count), live.count)
    }

    private var swipeContent: some View {
        SelectionSwipeView(
            session: $swipeSession,
            key: swipeKey,
            items: viewModel.visiblePhotos,
            style: .compress(.sky, noun: "фото"),
            picks: .right,
            isSelected: { viewModel.selection.contains($0.id) },
            setSelected: { photo, isOn in
                if viewModel.selection.contains(photo.id) != isOn { viewModel.toggle(photo) }
            },
            load: { photo, pixels in
                var meta = [DS.Format.bytes(photo.bytes), DS.Format.megapixels(photo.megapixels)]
                if photo.isLive { meta.insert("Live Photo", at: 0) } else if photo.isScreenshot { meta.insert("Скриншот", at: 0) }
                return await .asset(photo.asset, pixels: pixels, subtitle: meta.joined(separator: " · "))
            },
            caption: { photo, direction in
                guard direction == .right else { return nil }
                let saved = photo.bytes - viewModel.estimatedBytes(for: photo)
                return saved > 0 ? "≈ −\(DS.Format.bytes(saved))" : "Уже лёгкое"
            },
            finish: { swipeFinish }
        )
    }

    private var swipeFinish: some View {
        let count = viewModel.selection.count
        return SwipeReviewFinish(
            mode: .compressPhotos,
            title: "Все фото просмотрены",
            message: count == 0
                ? "Ничего не выбрано для сжатия"
                : "Выбрано \(count) фото · \(DS.Format.bytes(viewModel.selectedBytes))",
            onUndo: swipeSession.history.isEmpty ? nil : { undoLastSwipe() },
            onRestart: { swipeSession.restart(ids: viewModel.visiblePhotos.map(\.id)) },
            onGrid: { viewMode = .grid }
        ) {
            if count > 0 {
                Button(action: openSetup) {
                    HStack(spacing: DS.Spacing.xs) {
                        DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: .white)
                        Text("Сжать \(count) фото")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: .sky))
            }
        }
    }

    private func undoLastSwipe() {
        guard let step = swipeSession.popLast(),
              let photo = viewModel.photos.first(where: { $0.id == step.id }),
              viewModel.selection.contains(photo.id) != step.wasSelected else { return }
        viewModel.toggle(photo)
    }

    // MARK: Scanning

    private var scanning: some View {
        let progress = viewModel.scanProgress
        let share = progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0

        return VStack(spacing: DS.Spacing.l) {
            DSProgressRing(progress: share, swatch: .sky, lineWidth: 10) {
                ModeIllustration(mode: .compressPhotos, size: 72)
            }
            .frame(width: 128, height: 128)

            VStack(spacing: DS.Spacing.xxs) {
                Text("Взвешиваем фото")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(progress.total > 0
                     ? "\(progress.done.formatted(.number.locale(DS.Format.locale))) из \(progress.total.formatted(.number.locale(DS.Format.locale)))"
                     : "Читаем медиатеку…")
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
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("Фото занимают")
                    .dsFont(DS.Typography.overline)
                    .foregroundStyle(.white.opacity(0.8))
                Text(DS.Format.bytes(viewModel.totalBytes))
                    .dsFont(DS.Typography.display)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.totalBytes)))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                Text("\(viewModel.photos.count.formatted(.number.locale(DS.Format.locale))) фото · тяжёлые сверху")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
            ModeIllustration(mode: .compressPhotos, size: 104, showsSparkles: true)
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.m)
        .dsGlossy(.sky, radius: DS.Radius.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Фото занимают \(DS.Format.bytes(viewModel.totalBytes)), \(viewModel.photos.count) фото")
    }

    // MARK: Selection bar

    private var selectionBar: some View {
        HStack(spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.selection.count) фото")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.selection.count)))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(DS.Format.bytes(viewModel.selectedBytes))
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(viewModel.selectedBytes)))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .animation(.snappy, value: viewModel.selection)

            Spacer(minLength: DS.Spacing.xs)

            Button(action: openSetup) {
                HStack(spacing: DS.Spacing.xs) {
                    Text("Далее")
                    Image(systemName: "arrow.right")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: .sky))
            .fixedSize()
        }
        .padding(.leading, DS.Spacing.l)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }
}

// MARK: - Grid cell

/// Thumbnail with size, format / Live badges and a selection mark.
struct PhotoGridCell: View {
    let photo: LibraryPhoto
    let isSelected: Bool

    var body: some View {
        Color.clear
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay { VideoThumbnail(asset: photo.asset) }
            .overlay(alignment: .bottom) { footer }
            .overlay(alignment: .topLeading) { badge }
            .overlay(alignment: .topTrailing) {
                DSSelectionCheck(isOn: isSelected, swatch: .sky, size: 24)
                    .padding(6)
            }
            .overlay {
                DS.Swatch.sky.gradient
                    .opacity(isSelected ? 0.18 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(DS.Swatch.sky.gradient, lineWidth: 3)
                    .opacity(isSelected ? 1 : 0)
            }
            .shadow(color: DS.Swatch.sky.glow.opacity(isSelected ? 0.35 : 0), radius: 8, y: 4)
            .scaleEffect(isSelected ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.68), value: isSelected)
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
    }

    private var footer: some View {
        HStack(spacing: DS.Spacing.xxs) {
            Text(DS.Format.megapixels(photo.megapixels))
                .opacity(0.85)
            Spacer(minLength: 2)
            Text(DS.Format.bytes(photo.bytes))
                .fontWeight(.bold)
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.xs)
        .padding(.top, DS.Spacing.l)
        .padding(.bottom, 6)
        .background {
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
    }

    @ViewBuilder
    private var badge: some View {
        if photo.isLive || photo.format.badge != nil {
            HStack(spacing: 3) {
                if photo.isLive {
                    DSGlyphView(glyph: .live, size: 11, weight: 0.12, color: .white)
                }
                Text(photo.isLive ? "LIVE" : photo.format.badge ?? "")
            }
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.4)
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(Capsule().fill(.black.opacity(0.35)))
            .background(.ultraThinMaterial, in: Capsule())
            .padding(6)
        }
    }
}

#Preview {
    NavigationStack { PhotoCompressScreen() }
}
