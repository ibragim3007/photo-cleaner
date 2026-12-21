import SwiftUI

// MARK: - Title button

/// The title of «Похожие»: the open tab with a chevron, like the period on the photo swipes.
/// One series at a time adds where the pass is, under it.
struct SimilarTabButton: View {
    let tab: SimilarViewModel.Tab
    var detail: String?
    var isRefreshing = false
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Text(tab.title)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .contentTransition(.interpolate)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .rotationEffect(.degrees(isOpen ? -180 : 0))
                    if isRefreshing {
                        ProgressView().controlSize(.mini)
                    }
                }
                if let detail {
                    Text(detail)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textSecondary)
                        .contentTransition(.numericText())
                }
            }
            .frame(minHeight: 44)
            .animation(DS.Motion.press, value: isOpen)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityLabel(detail.map { "\(tab.title), \($0)" } ?? tab.title)
        .accessibilityHint("Choose duplicates or similar photos")
    }
}

// MARK: - Panel

/// Drop-down under the title: the two tabs as tiles, the twin of the swipe period panel.
struct SimilarTabPanel: View {
    let selection: SimilarViewModel.Tab
    /// Groups left in a tab.
    let groups: (SimilarViewModel.Tab) -> Int
    let onSelect: (SimilarViewModel.Tab) -> Void

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(SimilarViewModel.Tab.allCases, id: \.self) { tab in
                SimilarTabTile(tab: tab, groups: groups(tab), isSelected: tab == selection) {
                    onSelect(tab)
                }
            }
        }
        // Hugs the tiles: their spacer would otherwise stretch them down the screen.
        .fixedSize(horizontal: false, vertical: true)
        .padding(DS.Spacing.s)
        .background(shape.fill(DS.Palette.surface))
        .clipShape(shape)
        // No shadow: a stronger edge sets the panel off the screen under it.
        .overlay { shape.strokeBorder(DS.Palette.stroke, lineWidth: 1) }
    }
}

private struct SimilarTabTile: View {
    let tab: SimilarViewModel.Tab
    let groups: Int
    let isSelected: Bool
    let action: () -> Void

    private var glyph: DSGlyph { tab == .duplicates ? .copies : .sparkle }

    private var detail: String {
        groups == 0 ? String(localized: "sorted") : String(localized: "\(groups) groups")
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    DSGlyphView(glyph: glyph, size: 24, weight: 0.11, color: isSelected ? DS.Swatch.lagoon.onFill : DS.Swatch.lagoon.ink)
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(DS.Swatch.lagoon.fill)
                            .padding(5)
                            .background(Circle().fill(DS.Swatch.lagoon.onFill))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Spacer(minLength: DS.Spacing.s)
                Text(tab.title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? DS.Swatch.lagoon.onFill : DS.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(detail)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? DS.Swatch.lagoon.onFill.opacity(0.85) : DS.Palette.textSecondary)
            }
            .padding(DS.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .fill(isSelected ? DS.Swatch.lagoon.fill : DS.Palette.surfaceMuted)
            )
            .animation(DS.Motion.press, value: isSelected)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        .accessibilityLabel("\(tab.title), \(detail)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Mode chooser

/// Shown each time the screen opens on found groups: go through them as a grid,
/// or one series at a time. A tap picks; the toggle in the bar switches later.
struct SimilarModeChooser: View {
    let groups: Int
    let photos: Int
    let onChoose: (DSViewMode) -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            Spacer(minLength: 0)

            VStack(spacing: DS.Spacing.xs) {
                Text("How do you want to sort?")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .multilineTextAlignment(.center)
                Text("\(groups) groups · \(photos) photos")
                    .dsFont(DS.Typography.callout)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .dsAppear(index: 0)

            VStack(spacing: DS.Spacing.xs) {
                row(
                    .swipe,
                    glyph: .cards,
                    title: String(localized: "One Series at a Time"),
                    detail: String(localized: "One group on screen. Pick the shot to keep")
                )
                .dsAppear(index: 1)
                row(
                    .grid,
                    glyph: .grid,
                    title: String(localized: "Grid"),
                    detail: String(localized: "All groups at once. Tick what to delete")
                )
                .dsAppear(index: 2)
            }

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.screen)
    }

    private func row(_ mode: DSViewMode, glyph: DSGlyph, title: String, detail: String) -> some View {
        Button {
            DSHaptics.shared.play(.tap)
            onChoose(mode)
        } label: {
            HStack(spacing: DS.Spacing.s) {
                DSGlyphBadge(glyph: glyph, swatch: .lagoon, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(detail)
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(DS.Spacing.s)
            .dsSurface(radius: DS.Radius.l)
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
