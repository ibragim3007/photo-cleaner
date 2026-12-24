import SwiftUI

/// A swipe mode on Home: its name, today's figure and the user's own shots rising from
/// the bottom edge like a deck ready to be sorted.
struct ModeTile: View {
    let mode: AppMode
    /// Shots for the deck; `nil` while the library is being read, empty when there are none.
    var pictures: [HomePhotos.Picture]? = []
    /// Scan results or availability for this mode.
    var figure: Figure? = nil
    /// Free swipes left today — «Свайп фото».
    var swipeBalance: SwipeBalance? = nil
    /// «Начните здесь»: the tile worth opening first, with what it may free.
    var highlight: Highlight? = nil
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isHighlighted: Bool { highlight != nil }

    /// The one tile Home points at when no suggestion card is showing.
    struct Highlight: Equatable {
        let mode: AppMode
        /// Roughly what the mode frees; `nil` when it isn't about space (today's swipes).
        let bytes: Int64?
    }

    /// From «still measuring» to «found 312 photos».
    enum Figure: Equatable {
        /// Waiting for measurements.
        case loading
        /// The mode's first scan is running.
        case searching
        /// «312 фото · 1,1 ГБ».
        case found(count: String, bytes: Int64)
        /// Scanned, nothing there: «Мусора нет».
        case clean(String)
        /// Never scanned: an invitation, not a blank.
        case unchecked
        case unlimited
    }

    struct SwipeBalance: Equatable {
        let remaining: Int
        let streak: Int
    }

    var body: some View {
        Button(action: action) { tile }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mode.title)
            .accessibilityValue(accessibilityValue)
            .accessibilityHint(isHighlighted ? String(localized: "Recommended to start here. \(mode.accessibilityHint)") : mode.accessibilityHint)
            .animation(DS.Motion.standard, value: highlight)
            .accessibilityAddTraits(.isButton)
    }

    private var tile: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        return VStack(alignment: .leading, spacing: DS.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(mode.title)
                    .dsFont(DS.Typography.button)
                    .foregroundStyle(isHighlighted ? DS.Swatch.recommendation.onFill : DS.Palette.textPrimary)
                detail
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(isHighlighted ? DS.Swatch.recommendation.onFill : DS.Palette.textSecondary)
                    .contentTransition(.numericText())
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, DS.Spacing.m)

            Spacer(minLength: 0)
            deck
        }
        // Clears the «Начните здесь» tab; the same on both tiles, so their titles line up.
        .padding(.top, DS.Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(shape)
        .background(shape.fill(isHighlighted ? DS.Swatch.recommendation.fill : DS.Palette.surfaceMuted))
        .dsShimmer(in: shape, isActive: isHighlighted)
        .contentShape(shape)
        // Sits on the top edge, like «Выгода» on the paywall's plans.
        .overlay(alignment: .topLeading) {
            if isHighlighted {
                StartHereBadge()
                    .padding(.leading, DS.Spacing.m - 4)
                    .offset(y: -12)
                    .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            }
        }
    }

    private static let card = CGSize(width: 84, height: 112)

    /// The cards run past the tile's bottom edge, which cuts them off.
    @ViewBuilder
    private var deck: some View {
        let ground = isHighlighted ? DS.Swatch.recommendation.fill : DS.Palette.surfaceMuted
        Group {
            if let pictures, pictures.isEmpty {
                ModeIllustration(mode: mode, size: 96, ground: isHighlighted ? .accent : .muted)
                    .padding(.bottom, DS.Spacing.xs)
            } else {
                HomePhotoFan(
                    pictures: pictures ?? (0..<3).map { .bundled("loading-\($0)") },
                    card: Self.card, isVideo: mode == .swipeVideos, spread: 0.4, tilt: 10, rim: ground
                )
                .frame(height: Self.card.height - DS.Spacing.m, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var detail: some View {
        if let bytes = highlight?.bytes, bytes > 0 {
            savings(bytes)
        } else if let swipeBalance {
            HStack(spacing: DS.Spacing.xxs) {
                if swipeBalance.remaining > 0 {
                    Text("\(swipeBalance.remaining) swipes")
                    if swipeBalance.streak > 0 {
                        Image(systemName: "flame.fill")
                        Text("\(swipeBalance.streak)")
                    }
                } else {
                    Text("More tomorrow")
                }
            }
        } else {
            switch figure {
            case .found(let count, let bytes):
                Text("\(count) · \(DS.Format.bytes(bytes))")
            case .searching:
                Text("Searching…")
            case .loading:
                Text("000 photos · 0.0 GB").redacted(reason: .placeholder)
            case .clean(let text):
                Text(text)
            case .unlimited:
                Text("No limit")
            case .unchecked:
                Text("Check")
            case nil:
                EmptyView()
            }
        }
    }

    /// «Освободит до 1,2 ГБ», the figure stressed.
    private func savings(_ bytes: Int64) -> some View {
        let figure = Text(DS.Format.bytes(bytes)).fontWeight(.bold)
        return Text("Frees up to \(figure)")
            .monospacedDigit()
    }

    private var accessibilityValue: String {
        if let bytes = highlight?.bytes, bytes > 0 {
            return String(localized: "Frees up to \(DS.Format.bytes(bytes))")
        }
        if let swipeBalance {
            return swipeBalance.remaining > 0
                ? String(localized: "\(swipeBalance.remaining) swipes left")
                : String(localized: "New swipes tomorrow")
        }
        switch figure {
        case .found(let count, let bytes): return "\(count), \(DS.Format.bytes(bytes))"
        case .searching: return String(localized: "Searching")
        case .clean(let text): return text
        case .unlimited: return String(localized: "No limit")
        case .unchecked: return String(localized: "Not checked yet")
        case .loading, nil: return ""
        }
    }
}

/// «Начните здесь» on the highlighted tile's top edge: the tile's own blue,
/// cut out of the screen by a ring of background so it reads as a tab, not a sticker.
private struct StartHereBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "sparkles")
                .font(.system(size: 10, weight: .bold))
            Text("Start here")
                .dsFont(DS.Typography.overline)
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(DS.Swatch.recommendation.onFill)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Capsule().fill(DS.Swatch.recommendation.fill))
        .background(Capsule().inset(by: -3).fill(DS.Palette.background))
        .accessibilityHidden(true)
    }
}
