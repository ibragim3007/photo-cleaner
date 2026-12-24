import SwiftUI

/// A mode in Home's list: what it finds on the left, what it frees on the right.
/// The figures line up in one column, so the biggest win is easy to spot.
struct HomeModeRow: View {
    let mode: AppMode
    var figure: ModeTile.Figure?
    /// «Начните здесь»: the row worth opening first.
    var highlight: ModeTile.Highlight?
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isHighlighted: Bool { highlight != nil }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                HomeRowIcon(glyph: mode.glyph, swatch: mode.swatch)

                let texts = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: DS.Spacing.xs))
                texts {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.title)
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                        detail
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(isHighlighted ? DS.Palette.accentInk : DS.Palette.textSecondary)
                            .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    trailing
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .homeRowPadding()
            .background(isHighlighted ? DS.Palette.accentSoft : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomeRowButtonStyle())
        .animation(DS.Motion.standard, value: highlight)
        .animation(DS.Motion.standard, value: figure)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode.title)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(isHighlighted ? String(localized: "Recommended to start here. \(mode.accessibilityHint)") : mode.accessibilityHint)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var detail: some View {
        if isHighlighted {
            Text("Start here")
        } else {
            switch figure {
            case .found(let count, _): Text(count)
            case .searching:
                HStack(spacing: DS.Spacing.xs) {
                    SearchingDots(color: mode.tint)
                    Text("Searching…")
                }
            case .loading: Text("000 photos").redacted(reason: .placeholder)
            case .clean(let text): Text(text)
            case .unlimited, .unchecked, nil: Text(mode.tagline)
            }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch figure {
        case .found(_, let bytes) where bytes > 0:
            Text(DS.Format.bytes(bytes))
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .fixedSize()
        case .clean:
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(DS.Palette.Tint.keep)
        case .unchecked:
            Text("Check")
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.accentInk)
                .lineLimit(1)
                .fixedSize()
        default:
            EmptyView()
        }
    }

    private var accessibilityValue: String {
        switch figure {
        case .found(let count, let bytes): "\(count), \(DS.Format.bytes(bytes))"
        case .searching: String(localized: "Searching")
        case .clean(let text): text
        case .unchecked: String(localized: "Not checked yet")
        case .unlimited, .loading, nil: ""
        }
    }
}

/// The row's icon: a glyph on the mode's quiet tint.
struct HomeRowIcon: View {
    let glyph: DSGlyph
    let swatch: DS.Swatch

    var body: some View {
        DSGlyphView(glyph: glyph, size: 21, weight: 0.095, color: swatch.ink)
            .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)
            .background(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).fill(swatch.soft))
    }
}

/// Rows of one card light up in place: shrinking one would tear it out of the card.
struct HomeRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? DS.Palette.surfacePressed : .clear)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

extension View {
    /// The same insets for the modes and the vault, so their icons and text line up.
    func homeRowPadding() -> some View {
        padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, 10)
    }
}

private extension AppMode {
    var glyph: DSGlyph {
        switch self {
        case .swipePhotos, .swipeVideos: .cards
        case .compressPhotos: .squeeze
        case .compressVideos: .frame
        case .similarPhotos: .copies
        case .junkPhotos: .trash
        case .livePhotos: .live
        case .tournament: .trophy
        }
    }

    /// What the mode is for, while it has no figures to show.
    var tagline: String {
        switch self {
        case .swipePhotos, .swipeVideos: ""
        case .compressPhotos, .compressVideos: String(localized: "Lighter, nothing deleted")
        case .similarPhotos: String(localized: "Duplicates and bursts")
        case .junkPhotos: String(localized: "Blurry and dark shots")
        case .livePhotos: String(localized: "Same shot, no video")
        case .tournament: String(localized: "Two photos, pick the best")
        }
    }
}

/// Three dots in the mode's color, lighting up in turn — a scan at work.
private struct SearchingDots: View {
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.3)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.3) % 3
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(color)
                        .frame(width: 4.5, height: 4.5)
                        .opacity(index == step ? 1 : 0.3)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: step)
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 0) {
        HomeModeRow(mode: .similarPhotos, figure: .found(count: "46 groups", bytes: 1_400_000_000)) {}
        HomeModeRow(mode: .junkPhotos, figure: .unchecked) {}
        HomeModeRow(mode: .compressPhotos, figure: .searching) {}
        HomeModeRow(mode: .compressVideos, figure: .clean("No videos")) {}
    }
    .background(DS.Palette.surfaceMuted)
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
    .padding()
}
