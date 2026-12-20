import SwiftUI

// MARK: - Chooser

/// «С чего начнём?»: a big library picks a period before the first scan,
/// and any library can change it later from the title.
///
///  ┌──────────────────────────────────────┐
///  │            (illustration)            │
///  │           С чего начнём?             │
///  │  В медиатеке 22 000 фото. Начните…   │
///  │ ┌──────────────────────────────────┐ │
///  │ │ [3 мес] Последние 3 месяца    (✓)│ │
///  │ │         1 840 фото · ≈ 1 мин     │ │
///  │ └──────────────────────────────────┘ │
///  │  …                                   │
///  │        [ Начать поиск ]              │
///  └──────────────────────────────────────┘
struct SimilarScopeChooser: View {
    enum Style {
        /// In place of the scan, before the first one.
        case firstScan
        /// In a sheet over the groups.
        case change
    }

    let style: Style
    let options: [SimilarScopeOption]
    let libraryCount: Int
    let current: SimilarScope
    let recommended: SimilarScope
    let onStart: (SimilarScope) -> Void

    @State private var selection: SimilarScope?

    private var selected: SimilarScope { selection ?? (style == .firstScan ? recommended : current) }
    private var selectedOption: SimilarScopeOption? { options.first { $0.scope == selected } }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.l) {
                header
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                        SimilarScopeRow(
                            option: option,
                            isSelected: option.scope == selected,
                            isRecommended: style == .firstScan && option.scope == recommended,
                            isCurrent: style == .change && option.scope == current
                        ) {
                            DSHaptics.shared.play(.tap)
                            withAnimation(DS.Motion.press) { selection = option.scope }
                        }
                        .dsAppear(index: index + 1)
                    }
                }

                note
                    .dsAppear(index: options.count + 1)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, style == .firstScan ? DS.Spacing.l : DS.Spacing.xl)
            .padding(.bottom, DS.Spacing.l)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            startButton
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xs)
        }
    }

    private var header: some View {
        VStack(spacing: DS.Spacing.s) {
            if style == .firstScan {
                ModeIllustration(mode: .similarPhotos, size: 104, ground: .surface)
                    .padding(.bottom, DS.Spacing.xxs)
            }
            Text(style == .firstScan ? "Where should we start?" : "Where to look")
                .dsFont(DS.Typography.title)
                .foregroundStyle(DS.Palette.textPrimary)
            Text(message)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var message: String {
        return style == .firstScan
            ? String(localized: "Your library has \(libraryCount) photos. Start with recent ones: it's faster and your phone won't heat up. You can check the rest later with one tap.")
            : String(localized: "Photos already checked aren't analyzed again, so widening the period is quick. Only new photos take time.")
    }

    private var note: some View {
        HStack(alignment: .top, spacing: DS.Spacing.xs) {
            DSGlyphView(glyph: .shield, size: 16, weight: 0.1, color: DS.Palette.textTertiary)
            Text("Duplicates of new photos are searched among checked ones too, so a copy from an old album won't slip through.")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DS.Spacing.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var startButton: some View {
        let isUnchanged = style == .change && selected == current
        return Button {
            DSHaptics.shared.play(.tap)
            onStart(selected)
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: isUnchanged ? "checkmark" : "sparkle.magnifyingglass")
                    .font(.system(size: 16, weight: .bold))
                Text(isUnchanged ? "Done" : "Start Search")
                if !isUnchanged, let option = selectedOption {
                    Text("· \(option.duration)")
                        .opacity(0.8)
                        .contentTransition(.interpolate)
                }
            }
            .animation(DS.Motion.press, value: selected)
        }
        .buttonStyle(DSPrimaryButtonStyle())
    }
}

// MARK: - Row

/// One period: a little calendar page, its name, photo count and time, a check on the right.
private struct SimilarScopeRow: View {
    let option: SimilarScopeOption
    let isSelected: Bool
    let isRecommended: Bool
    let isCurrent: Bool
    let action: () -> Void

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous) }

    /// More than five minutes of work on photos the phone hasn't seen.
    private var isLong: Bool {
        Double(option.newPhotos) / SimilarScanPace.photosPerSecond > 300
    }

    private var detail: String {
        let photos = String(localized: "\(option.photos) photos")
        if option.photos == 0 { return String(localized: "no photos") }
        if option.newPhotos == 0 { return String(localized: "\(photos) · already checked") }
        return "\(photos) · \(option.duration)"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                SimilarScopeBadge(scope: option.scope, size: 48)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: DS.Spacing.xs) {
                        Text(option.scope.title)
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .lineLimit(1)
                        if isRecommended {
                            tag("Recommended")
                        } else if isCurrent {
                            tag("Current")
                        }
                    }
                    Text(detail)
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textSecondary)
                    if isLong {
                        HStack(spacing: 4) {
                            Image(systemName: "thermometer.medium")
                                .font(.system(size: 11, weight: .bold))
                            Text("Slow, your phone may heat up")
                        }
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Swatch.amber.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                DSSelectionCheck(isOn: isSelected, size: 26)
            }
            .padding(DS.Spacing.s)
            .dsSurface(radius: DS.Radius.l)
            .overlay {
                shape
                    .strokeBorder(DS.Palette.accent, lineWidth: DS.Line.emphasis)
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(shape)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecommended ? String(localized: "\(option.scope.title), \(detail), recommended") : "\(option.scope.title), \(detail)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(DS.Palette.accentInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(DS.Palette.accentSoft))
            .fixedSize()
    }
}

// MARK: - Badge

/// A tiny tear-off calendar page: a solid brand strip with two binding rings on top,
/// the period in big digits below. Flat, in the icon's blue.
struct SimilarScopeBadge: View {
    let scope: SimilarScope
    var size: CGFloat = 48

    private var figure: (big: String, small: String) {
        switch scope {
        case let .recent(months): ("\(months)", String(localized: "mo", comment: "Short for months, under a number"))
        case let .since(year): ("’\(String(format: "%02d", year % 100))", String(localized: "since", comment: "Under a short year: ’24"))
        case .all: ("∞", String(localized: "all", comment: "Under the ∞ sign"))
        }
    }

    var body: some View {
        let radius = size * 0.28
        let band = size * 0.26
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(DS.Palette.accentSoft)

            Rectangle()
                .fill(DS.Palette.accent)
                .frame(height: band)

            HStack(spacing: size * 0.3) {
                ring
                ring
            }
            .offset(y: band * 0.5 - size * 0.06)

            VStack(spacing: -size * 0.03) {
                Text(figure.big)
                    .font(.system(size: size * 0.36, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(figure.small)
                    .font(.system(size: size * 0.16, weight: .bold, design: .rounded))
            }
            .foregroundStyle(DS.Palette.accentInk)
            .padding(.top, band - size * 0.02)
            .frame(maxHeight: .infinity)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }

    private var ring: some View {
        Capsule()
            .fill(DS.Palette.onAccent)
            .frame(width: size * 0.07, height: size * 0.16)
    }
}

// MARK: - Title

/// Navigation title with the period under it; opens the period sheet.
struct SimilarScopeTitle: View {
    let title: String
    let scope: SimilarScope
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.Palette.textPrimary)
                HStack(spacing: 3) {
                    Text(scope.shortTitle)
                        .contentTransition(.interpolate)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .heavy))
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Palette.accentInk)
            }
            .padding(.horizontal, DS.Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityLabel("\(title), \(scope.title)")
        .accessibilityHint("Choose the search period")
    }
}

// MARK: - Check more

/// «Проверить ещё»: the next stretch back in time, at the end of the list.
struct SimilarMoreCard: View {
    let option: SimilarScopeOption
    let action: () -> Void


    private var detail: String {
        let added = max(0, option.newPhotos)
        guard added > 0 else { return String(localized: "already checked, quick") }
        return String(localized: "\(added) photos · \(option.duration)")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                SimilarScopeBadge(scope: option.scope, size: 48)

                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("Check More")
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Palette.textSecondary)
                    Text(option.addedTitle ?? option.scope.title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(detail)
                        .dsFont(DS.Typography.callout)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.Palette.onAccent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(DS.Palette.accent))
            }
            .padding(DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.xxs)
            .dsSurface(radius: DS.Radius.l)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Check more: \(option.addedTitle ?? option.scope.title), \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("Chooser") {
    SimilarScopeChooser(
        style: .firstScan,
        options: [
            SimilarScopeOption(scope: .recent(months: 3), photos: 1_840, newPhotos: 1_840),
            SimilarScopeOption(scope: .recent(months: 12), photos: 6_200, newPhotos: 6_200),
            SimilarScopeOption(scope: .all, photos: 22_000, newPhotos: 22_000),
        ],
        libraryCount: 22_000,
        current: .all,
        recommended: .recent(months: 3),
        onStart: { _ in }
    )
    .dsScreenBackground()
}

#Preview("More") {
    SimilarMoreCard(
        option: SimilarScopeOption(scope: .since(year: 2025), photos: 9_000, newPhotos: 6_200, added: .year(2025)),
        action: {}
    )
    .padding()
    .dsScreenBackground()
}
