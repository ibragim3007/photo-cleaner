import SwiftUI

/// Choose how to compress: lossless, or "compact" with a strength slider.
/// The size card above updates live as the settings change.
struct CompressSetupView: View {
    @Bindable var viewModel: VideoCompressViewModel
    @State private var paywall: PaywallSource?
    @State private var credits = CompressCredits.shared
    @State private var premium = PremiumAccess.shared

    private var isLocked: Bool { !credits.allows(viewModel.selection.count) }

    /// Room above the bottom bar. The settings have to fit in it, so the pictures give way.
    @State private var roomHeight: CGFloat = 0

    private var fanSize: CGSize? {
        switch roomHeight {
        case 660...: CGSize(width: 112, height: 150)
        case 540...: CGSize(width: 60, height: 80)
        default: nil
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.l) {
                if let fanSize {
                    VideoFan(videos: viewModel.selectedVideos, cardSize: fanSize)
                        .padding(.top, DS.Spacing.s)
                        .dsAppear(index: 0)
                }

                SizeComparisonCard(before: viewModel.selectedBytes, after: viewModel.estimatedBytes, isCounting: !viewModel.isEstimateReady)
                    .dsAppear(index: 1)

                VStack(spacing: DS.Spacing.s) {
                    DSSegmentedPicker(
                        selection: $viewModel.quality,
                        options: VideoCompressViewModel.Quality.allCases,
                        swatch: .ocean
                    ) { quality, isSelected in
                        HStack(spacing: DS.Spacing.xs) {
                            DSGlyphView(glyph: quality.glyph, size: 18, color: isSelected ? DS.Swatch.ocean.onFill : DS.Palette.textSecondary)
                            Text(quality.title)
                                .dsFont(DS.Typography.button)
                        }
                    }

                    ZStack {
                        switch viewModel.quality {
                        case .lossless:
                            losslessCard
                                .transition(.asymmetric(
                                    insertion: .move(edge: .leading).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)
                                ))
                        case .reduced:
                            reducedCard
                                .transition(.asymmetric(
                                    insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .trailing).combined(with: .opacity)
                                ))
                        }
                    }
                    .animation(.spring(response: 0.45, dampingFraction: 0.85), value: viewModel.quality)
                }
                .dsAppear(index: 2)

                safetyNote
                    .dsAppear(index: 3)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.top - $0.safeAreaInsets.bottom } action: { roomHeight = $0 }
        .dsBottomBar {
            VStack(spacing: DS.Spacing.s) {
            if !premium.isPremium {
                CompressCreditsBar(selected: viewModel.selection.count, swatch: .ocean, onUpgrade: upgrade)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            Button {
                if isLocked { upgrade() } else { viewModel.start() }
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    ProActionIcon(isLocked: isLocked) {
                        DSGlyphView(glyph: .squeeze, size: 20, color: DS.Palette.onAccent)
                    }
                    Text("Compress \(viewModel.selection.count) videos")
                        .contentTransition(.numericText())
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
            .disabled(viewModel.selection.isEmpty)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xs)
        }
        .fullScreenCover(item: $paywall) { source in
            PaywallView(source: source, subject: PaywallSubject(
                ids: viewModel.selectedVideos.map(\.id), count: viewModel.selection.count,
                bytes: viewModel.estimatedSavings, isVideo: true
            ))
        }
        .task { await viewModel.loadProbes() }
    }

    private func upgrade() {
        DSHaptics.shared.play(.tap)
        paywall = .compress
    }

    // MARK: Lossless

    private var losslessCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            CompressFeatureRow(
                glyph: .frame,
                title: String(localized: "Original resolution"),
                detail: String(localized: "Same frame size and frame rate")
            )
            CompressFeatureRow(
                glyph: .chip,
                title: String(localized: "HEVC codec"),
                detail: String(localized: "Modern compression: same picture, less space")
            )
            CompressFeatureRow(
                glyph: .shield,
                title: String(localized: "No compromises"),
                detail: String(localized: "Already compressed videos are skipped, so they won't get worse")
            )

            if let note = skipNote {
                skipBanner(note)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(DS.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsSurface()
        .animation(DS.Motion.standard, value: skipNote)
    }

    private var skipNote: String? {
        let skipped = viewModel.estimatedSkipCount
        let total = viewModel.selection.count
        guard skipped > 0, viewModel.isEstimateReady else { return nil }
        if skipped == total {
            return String(localized: "These videos are already compressed efficiently. To make them smaller, choose Compact.")
        }
        return String(localized: "\(skipped) of \(total) videos are already compressed efficiently and will be skipped.")
    }

    private func skipBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphView(glyph: .sparkle, size: 18, color: DS.Swatch.gold.ink)
            Text(text)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(DS.Swatch.gold.soft)
        }
    }

    // MARK: Reduced

    private var reducedCard: some View {
        let zone = Zone(viewModel.reduction)

        return VStack(alignment: .leading, spacing: DS.Spacing.m) {
            // No percent here: the one on the size card is what the file really loses.
            Text("Compression Level")
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)

            VStack(spacing: DS.Spacing.xxs) {
                DSSlider(
                    value: $viewModel.reduction,
                    range: VideoCompressViewModel.reductionRange,
                    step: 0.05,
                    swatch: .ocean,
                    marks: [0.1, 0.3, 0.5, 0.7, 0.9],
                    accessibilityLabel: String(localized: "Compression Level"),
                    valueText: { Zone($0).title }
                )
                HStack {
                    Text("Quality")
                    Spacer()
                    Text("Size")
                }
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textTertiary)
            }

            Rectangle()
                .fill(DS.Palette.hairline)
                .frame(height: 1)

            CompressFeatureRow(glyph: zone.glyph, title: zone.title, detail: zone.detail)
                .id(zone)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: zone)

            if let change = viewModel.resolutionChange {
                CompressFeatureRow(
                    glyph: .frame,
                    title: String(localized: "Resolution"),
                    detail: change.from == change.to ? String(localized: "Stays the original") : String(localized: "So the picture doesn't break up"),
                    trailing: change.from == change.to ? change.from : "\(change.from) → \(change.to)"
                )
                .animation(.snappy, value: change.to)
            }
        }
        .padding(DS.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsSurface()
    }

    /// What the chosen strength means in plain words.
    private enum Zone: Hashable {
        case subtle, balanced, compact, maximum

        init(_ share: Double) {
            switch share {
            case ..<0.32: self = .subtle
            case ..<0.62: self = .balanced
            case ..<0.82: self = .compact
            default: self = .maximum
            }
        }

        var title: String {
            switch self {
            case .subtle: String(localized: "Barely noticeable")
            case .balanced: String(localized: "Balanced")
            case .compact: String(localized: "Much lighter")
            case .maximum: String(localized: "Maximum")
            }
        }

        var detail: String {
            switch self {
            case .subtle: String(localized: "You'll only see a difference side by side, frame by frame")
            case .balanced: String(localized: "Great quality for watching on a phone")
            case .compact: String(localized: "Softer details, but much lighter videos")
            case .maximum: String(localized: "For archiving and sending in messaging apps")
            }
        }

        var glyph: DSGlyph {
            switch self {
            case .subtle: .shield
            case .balanced: .sparkle
            case .compact: .squeeze
            case .maximum: .feather
            }
        }
    }

    // MARK: Footer

    private var safetyNote: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphView(glyph: .shield, size: 20, color: DS.Swatch.keep.ink)
            Text("Compressed copies appear in your library with the same date and in the same albums. Delete the originals yourself once you've checked the result.")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DS.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
