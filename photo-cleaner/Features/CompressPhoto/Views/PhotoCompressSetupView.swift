import SwiftUI

/// Choose how to compress, judging by a real before / after of one selected photo.
/// The size card updates live as the settings change.
struct PhotoCompressSetupView: View {
    @Bindable var viewModel: PhotoCompressViewModel
    @State private var paywall: PaywallSource?
    @State private var credits = CompressCredits.shared
    @State private var premium = PremiumAccess.shared

    /// Photos the run would replace.
    private var runCount: Int {
        viewModel.preset == .removeLive ? viewModel.selectedLiveCount : viewModel.selection.count
    }

    private var isLocked: Bool { !credits.allows(runCount) }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.l) {
                preview
                    .dsAppear(index: 0)

                SizeComparisonCard(before: viewModel.selectedBytes, after: viewModel.estimatedBytes, isCounting: !viewModel.isEstimateReady, swatch: .ocean)
                    .dsAppear(index: 1)

                VStack(spacing: DS.Spacing.s) {
                    if viewModel.availablePresets.count > 1 {
                        DSSegmentedPicker(
                            selection: $viewModel.preset,
                            options: viewModel.availablePresets,
                            swatch: .ocean
                        ) { preset, isSelected in
                            HStack(spacing: DS.Spacing.xxs) {
                                DSGlyphView(glyph: preset.glyph, size: 18, color: isSelected ? DS.Swatch.ocean.onFill : DS.Palette.textSecondary)
                                Text(preset.title)
                                    .dsFont(DS.Typography.button)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .padding(.horizontal, DS.Spacing.xxs)
                        }
                    }

                    ZStack {
                        switch viewModel.preset {
                        case .gentle:
                            gentleCard
                                .transition(.move(edge: .leading).combined(with: .opacity))
                        case .compact:
                            compactCard
                                .transition(viewModel.selectionHasLive
                                            ? .opacity
                                            : .move(edge: .trailing).combined(with: .opacity))
                        case .removeLive:
                            removeLiveCard
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.45, dampingFraction: 0.85), value: viewModel.preset)
                }
                .dsAppear(index: 2)

                if viewModel.selectionHasLive && viewModel.preset != .removeLive {
                    liveCard
                        .dsAppear(index: 3)
                }

                safetyNote
                    .dsAppear(index: 4)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .dsBottomBar {
            VStack(spacing: DS.Spacing.s) {
            if !premium.isPremium {
                CompressCreditsBar(selected: runCount, swatch: .ocean, onUpgrade: upgrade)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            Button {
                if isLocked { upgrade() } else { viewModel.start() }
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    ProActionIcon(isLocked: isLocked) {
                        DSGlyphView(glyph: viewModel.preset.glyph, size: 20, color: DS.Palette.onAccent)
                    }
                    Text(viewModel.preset == .removeLive
                         ? "Remove Live from \(viewModel.selectedLiveCount) photos"
                         : "Compress \(viewModel.selection.count) photos")
                        .contentTransition(.numericText())
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
            .disabled(viewModel.preset == .removeLive ? viewModel.selectedLiveCount == 0 : viewModel.selection.isEmpty)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xs)
        }
        .fullScreenCover(item: $paywall) { source in PaywallView(source: source, subject: paywallSubject) }
        .task(id: PreviewKey(sample: viewModel.sample?.id, settings: viewModel.settings)) {
            // Debounce slider drags; a new key cancels the previous render.
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            await viewModel.renderPreview()
        }
        .task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            viewModel.settleEstimate()
        }
    }

    /// The photos the run would replace, and what it would free.
    private var paywallSubject: PaywallSubject {
        let removesMotion = viewModel.preset == .removeLive
        let photos = removesMotion ? viewModel.selectedPhotos.filter(\.isLive) : viewModel.selectedPhotos
        return PaywallSubject(
            ids: photos.map(\.id), count: runCount,
            bytes: max(0, viewModel.selectedBytes - viewModel.estimatedBytes), removesMotion: removesMotion
        )
    }

    private func upgrade() {
        DSHaptics.shared.play(.tap)
        paywall = .compress
    }

    private struct PreviewKey: Hashable {
        let sample: String?
        let settings: PhotoCompressionSettings
    }

    // MARK: Preview

    private var preview: some View {
        VStack(spacing: DS.Spacing.s) {
            PhotoCompareCard(
                original: viewModel.previewOriginal,
                compressed: viewModel.previewCompressed,
                originalBytes: viewModel.sample?.bytes ?? 0,
                compressedBytes: viewModel.previewBytes,
                isRendering: viewModel.isRenderingPreview
            )
            // Low enough to keep the preset picker above the bottom bar on small screens.
            .aspectRatio(4 / 2.6, contentMode: .fit)
            .id(viewModel.sample?.id)
            .transition(.opacity)
            .animation(DS.Motion.standard, value: viewModel.sample?.id)

            HStack(spacing: DS.Spacing.s) {
                HStack(spacing: DS.Spacing.xxs) {
                    Image(systemName: "hand.tap")
                    Text("Double-tap to zoom")
                }
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                Spacer(minLength: DS.Spacing.xs)
                if viewModel.selection.count > 1 {
                    sampleSwitcher
                }
            }
            .padding(.horizontal, DS.Spacing.xxs)
        }
    }

    private var sampleSwitcher: some View {
        HStack(spacing: DS.Spacing.xxs) {
            switcherButton("chevron.left", label: "Previous photo") { viewModel.showSample(offset: -1) }
            Text("\(min(viewModel.sampleIndex, viewModel.selection.count - 1) + 1) of \(viewModel.selection.count)")
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(minWidth: 52)
            switcherButton("chevron.right", label: "Next photo") { viewModel.showSample(offset: 1) }
        }
        .animation(.snappy, value: viewModel.sampleIndex)
        .sensoryFeedback(.selection, trigger: viewModel.sampleIndex)
    }

    private func switcherButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.Palette.accentInk)
                .frame(width: 32, height: 32)
                .background(Circle().fill(DS.Palette.surface))
                .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .accessibilityLabel(label)
    }

    // MARK: Gentle

    private var gentleCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            CompressFeatureRow(
                glyph: .frame,
                title: String(localized: "Original resolution"),
                detail: String(localized: "Every pixel stays put"),
                swatch: .ocean,
                trailing: viewModel.resolutionChange?.from
            )
            CompressFeatureRow(
                glyph: .chip,
                title: String(localized: "HEIC format"),
                detail: String(localized: "Modern compression: same shot, less space"),
                swatch: .ocean
            )
            CompressFeatureRow(
                glyph: .shield,
                title: String(localized: "No compromises"),
                detail: String(localized: "Metadata, HDR and depth are kept. Photos that are already light get skipped"),
                swatch: .ocean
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
            return String(localized: "These photos are already efficiently compressed. To shrink them, choose Compact.")
        }
        return String(localized: "About \(skipped) of \(total) photos are already efficiently compressed, so we'll skip them.")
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

    // MARK: Compact

    private var compactCard: some View {
        let zone = Zone(viewModel.strength)

        return VStack(alignment: .leading, spacing: DS.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Compression level")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Spacer()
                Text("\(Int((viewModel.strength * 100).rounded()))%")
                    .dsFont(DS.Typography.title)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: viewModel.strength))
                    .foregroundStyle(DS.Palette.accentInk)
                    .animation(.snappy, value: viewModel.strength)
            }

            VStack(spacing: DS.Spacing.xxs) {
                DSSlider(
                    value: $viewModel.strength,
                    range: PhotoCompressViewModel.strengthRange,
                    step: 0.05,
                    swatch: .ocean,
                    marks: [0.1, 0.3, 0.5, 0.7, 0.9],
                    accessibilityLabel: "Compression level",
                    valueText: { "\(Int(($0 * 100).rounded()))%" }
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

            CompressFeatureRow(glyph: zone.glyph, title: zone.title, detail: zone.detail, swatch: .ocean)
                .id(zone)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: zone)

            if let change = viewModel.resolutionChange {
                CompressFeatureRow(
                    glyph: .frame,
                    title: String(localized: "Resolution"),
                    detail: change.from == change.to ? String(localized: "Stays the same") : String(localized: "Plenty for a phone screen"),
                    swatch: .ocean,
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
            case ..<0.35: self = .subtle
            case ..<0.6: self = .balanced
            case ..<0.8: self = .compact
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
            case .subtle: String(localized: "You'll only see a difference when zoomed way in")
            case .balanced: String(localized: "Great quality for viewing and printing")
            case .compact: String(localized: "Fine details get softer, but photos get several times lighter")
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

    // MARK: Remove Live

    private var removeLiveCard: some View {
        let plain = viewModel.selection.count - viewModel.selectedLiveCount

        return VStack(alignment: .leading, spacing: DS.Spacing.m) {
            CompressFeatureRow(
                glyph: .live,
                title: String(localized: "Motion only"),
                detail: String(localized: "We'll remove the video from the Live Photo and keep a regular photo"),
                swatch: .ocean,
                trailing: "\(viewModel.selectedLiveCount) Live"
            )
            CompressFeatureRow(
                glyph: .shield,
                title: String(localized: "Photo stays the same"),
                detail: String(localized: "Same file: quality, resolution, format and metadata stay untouched"),
                swatch: .ocean
            )

            if plain > 0 {
                skipBanner(String(localized: "Regular photos without Live in the selection stay untouched: \(plain)"))
            }
        }
        .padding(DS.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsSurface()
    }

    // MARK: Live Photo

    private var liveCard: some View {
        HStack(spacing: DS.Spacing.s) {
            DSGlyphBadge(glyph: .live, swatch: .ocean, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Keep Live Photo")
                    .dsFont(DS.Typography.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(viewModel.keepsLive
                     ? "The motion stays, and only the photo gets compressed"
                     : "You'll keep a regular photo and free up more space")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: DS.Spacing.xs)
            DSToggle(isOn: $viewModel.keepsLive, swatch: .ocean, accessibilityLabel: String(localized: "Keep Live Photo"))
        }
        .padding(DS.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsSurface()
        .animation(DS.Motion.standard, value: viewModel.keepsLive)
    }

    // MARK: Footer

    private var safetyNote: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            DSGlyphView(glyph: .gridSpot, size: 20, color: DS.Swatch.keep.ink)
            Text(viewModel.preset == .removeLive
                 ? "Photos without Live will replace the originals with the same date, location, favorites and albums. Originals stay in Recently Deleted for 30 days."
                 : "Compressed photos will replace the originals with the same date, location, favorites and albums. Originals stay in Recently Deleted for 30 days.")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DS.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
