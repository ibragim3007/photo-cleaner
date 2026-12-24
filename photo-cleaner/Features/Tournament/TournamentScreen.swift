import Photos
import SwiftUI

/// «Турнир фото», from the loudest to the quietest: the next series of similar shots,
/// a cup to play, the hall with the cups' winners.
struct TournamentScreen: View {
    @State private var tournament = Tournament.shared
    @State private var match: Tournament.Kind?
    @State private var isReviewing = false
    @State private var hallID: String?
    @State private var isHallOpen = false
    @Namespace private var hallZoom
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dsScreenBackground()
            .navigationTitle(AppMode.tournament.title)
            .navigationBarTitleDisplayMode(.inline)
            .task { await tournament.load() }
            .onChange(of: scenePhase) { _, phase in
                // Back from Settings with access, or from Фото with changes.
                guard phase == .active, match == nil else { return }
                Task { await tournament.load() }
            }
            .fullScreenCover(item: $match) { MatchScreen(kind: $0) }
            .sheet(isPresented: $isReviewing) { TournamentReview() }
            .fullScreenCover(isPresented: $isHallOpen) {
                HallViewer(selection: $hallID)
                    .navigationTransition(.zoom(sourceID: hallID ?? "", in: hallZoom))
            }
            .dsToast($tournament.toast)
            .onDisappear { tournament.toast = nil }
    }

    @ViewBuilder
    private var content: some View {
        switch tournament.access {
        case .loading:
            ProgressView()
        case .denied:
            DSEmptyState(
                systemName: "photo.badge.exclamationmark",
                tint: DS.Palette.Tint.sunset,
                title: String(localized: "Photo access needed"),
                message: String(localized: "Allow full access to your library in Settings to hold a tournament")
            ) {
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .buttonStyle(.dsPrimary)
            }
        case .ready:
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.grid) {
                    SeriesCard(tournament: tournament) { if tournament.startSeries() { match = .series } }
                        .dsAppear(index: 0)
                    if !tournament.marked.isEmpty {
                        markedRow
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }
                    CupCard(
                        tournament: tournament,
                        onContinue: { match = .cup },
                        onStart: { if tournament.startCup() { match = .cup } }
                    )
                    .dsAppear(index: 1)
                    hall
                        .padding(.top, DS.Spacing.s)
                        .dsAppear(index: 2)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xxl)
                .animation(DS.Motion.standard, value: tournament.marked.isEmpty)
            }
            .scrollIndicators(.hidden)
        }
    }

    /// The losers so far, on their way to being checked and deleted.
    private var markedRow: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        let texts = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: DS.Spacing.xs))
        return Button { isReviewing = true } label: {
            HStack(spacing: DS.Spacing.s) {
                HomeRowIcon(glyph: .trash, swatch: .delete)
                texts {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("For deletion")
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text("\(tournament.marked.count) photos")
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(DS.Format.bytes(tournament.markedBytes))
                        .dsFont(DS.Typography.headline)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .homeRowPadding()
            .contentShape(Rectangle())
        }
        .buttonStyle(HomeRowButtonStyle())
        .background(DS.Palette.surfaceMuted)
        .clipShape(shape)
        .accessibilityElement(children: .combine)
    }

    private var hall: some View {
        let hall = tournament.hall
        return VStack(alignment: .leading, spacing: DS.Spacing.s) {
            DSSectionHeader(
                title: String(localized: "Hall of fame"),
                subtitle: hall.isEmpty ? String(localized: "Cup winners will appear here") : nil
            )
            if !hall.isEmpty {
                HallGrid(hall: hall, zoom: hallZoom) { id in
                    hallID = id
                    isHallOpen = true
                }
            }
        }
    }
}

// MARK: - Series

/// The next series, with its own shots: the one loud thing on the screen.
private struct SeriesCard: View {
    let tournament: Tournament
    let action: () -> Void

    /// The unfinished one first.
    private var shots: [String]? { tournament.matches.series?.shots ?? tournament.ready.first }
    private var isUnfinished: Bool { tournament.matches.series?.canUndo ?? false }

    var body: some View {
        VStack(spacing: DS.Spacing.m) {
            if let shots {
                fan(shots)
                texts(
                    title: String(localized: "\(shots.count) similar shots"),
                    detail: String(localized: "Pick the better of two until the best one is left")
                )
                Button(isUnfinished ? "Continue" : "Start", action: action)
                    .buttonStyle(.dsPrimary)
            } else if tournament.isSearching {
                ProgressView()
                    .frame(height: 168)
                texts(
                    title: String(localized: "Looking for similar shots"),
                    detail: String(localized: "It only takes a moment")
                )
            } else {
                DSGlyphBadge(glyph: .sparkle, swatch: .keep, size: DS.Size.iconBadgeLarge)
                    .padding(.top, DS.Spacing.xs)
                texts(
                    title: String(localized: "No series left"),
                    detail: String(localized: "New similar shots will show up here")
                )
            }
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous).fill(DS.Palette.surfaceMuted))
        .animation(DS.Motion.standard, value: shots)
        .animation(DS.Motion.standard, value: tournament.isSearching)
    }

    private func texts(title: String, detail: String) -> some View {
        VStack(spacing: DS.Spacing.xxs) {
            Text(title)
                .dsFont(DS.Typography.title)
                .foregroundStyle(DS.Palette.textPrimary)
            Text(detail)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .multilineTextAlignment(.center)
    }

    /// Two shots leaning on each other: that's what the match is.
    private func fan(_ shots: [String]) -> some View {
        HStack(spacing: -18) {
            ForEach(Array(shots.prefix(2).enumerated()), id: \.element) { index, id in
                if let asset = tournament.asset(id) {
                    let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    VideoThumbnail(asset: asset, pixelSide: 480)
                        .frame(width: 112, height: 148)
                        .clipShape(shape)
                        .background(shape.inset(by: -4).fill(DS.Palette.surfaceMuted))
                        .rotationEffect(.degrees(index == 0 ? -6 : 6))
                }
            }
        }
        .frame(height: 168)
        .id(shots)
        .transition(.opacity)
        .accessibilityHidden(true)
    }
}

// MARK: - Cup

/// A new cup — its size and the year it's drawn from — or the one left unfinished.
private struct CupCard: View {
    @Bindable var tournament: Tournament
    let onContinue: () -> Void
    let onStart: () -> Void

    /// With no series to play, the cup is the thing to do here.
    private var isLoud: Bool {
        tournament.matches.series == nil && tournament.ready.isEmpty && !tournament.isSearching
    }

    /// Setting up a new cup over an unfinished one, which stays until the new one starts.
    @State private var isReplacing = false

    var body: some View {
        let cup = tournament.matches.cup.flatMap { $0.standing.winner == nil ? $0 : nil }
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            if let cup, !isReplacing {
                unfinished(cup)
            } else {
                header(title: String(localized: "Cup"), detail: newDetail)
                VStack(alignment: .leading, spacing: DS.Spacing.m) {
                    if let size = tournament.playableCupSize { setup(size) }
                }
                if let cup {
                    quiet(String(localized: "Back to the cup of \(cup.size)")) { isReplacing = false }
                        .padding(.top, -DS.Spacing.s)
                }
            }
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous).fill(DS.Palette.surfaceMuted))
        .animation(DS.Motion.standard, value: tournament.matches.cup)
        .animation(DS.Motion.standard, value: isReplacing)
        .animation(DS.Motion.standard, value: tournament.cupSizes)
    }

    private var newDetail: String {
        tournament.playableCupSize == nil
            ? String(localized: "Needs at least \(CupMatch.sizes[0]) photos")
            : String(localized: "Random photos, one winner")
    }

    private func header(title: String, detail: String) -> some View {
        HStack(spacing: DS.Spacing.s) {
            HomeRowIcon(glyph: .trophy, swatch: .gold)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func setup(_ size: Int) -> some View {
        if tournament.cupSizes.count > 1 {
            CupSizePicker(sizes: tournament.cupSizes, selection: size) { tournament.cupSize = $0 }
        }
        if tournament.years.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: DS.Spacing.xs) {
                    yearChip(String(localized: "All time"), nil)
                    ForEach(tournament.years, id: \.self) { yearChip(String($0), $0) }
                }
                .padding(.horizontal, DS.Spacing.m)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -DS.Spacing.m)
        }
        // The size is right above, unless there's nothing to choose from.
        Button(tournament.cupSizes.count > 1 ? "Start Cup" : "Start Cup of \(size)") {
            isReplacing = false
            onStart()
        }
            .buttonStyle(CupButtonStyle(isLoud: isLoud))
    }

    private func yearChip(_ title: String, _ year: Int?) -> some View {
        CupYearChip(title: title, isOn: tournament.year == year) { tournament.year = year }
    }

    @ViewBuilder
    private func unfinished(_ cup: CupMatch) -> some View {
        let now = cup.standing
        header(
            title: String(localized: "Cup of \(cup.size)"),
            detail: "\(CupMatch.roundName(now.roundSize)) · " + String(localized: "\(now.playedInRound + 1) of \(now.duelsInRound)")
        )
        VStack(spacing: DS.Spacing.xxs) {
            Button("Continue", action: onContinue)
                .buttonStyle(CupButtonStyle(isLoud: isLoud))
            quiet(String(localized: "New Cup")) { isReplacing = true }
        }
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .dsFont(DS.Typography.button)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle())
    }
}

/// 32 · 64 · 128 on the card's muted ground, where the DS picker's own track wouldn't show.
private struct CupSizePicker: View {
    let sizes: [Int]
    let selection: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(sizes, id: \.self) { size in
                let isOn = size == selection
                let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                Button { onSelect(size) } label: {
                    Text(verbatim: "\(size)")
                        .dsFont(DS.Typography.number)
                        .foregroundStyle(isOn ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(shape.fill(DS.Palette.surface))
                        .overlay(shape.strokeBorder(
                            isOn ? DS.Palette.accent : DS.Palette.hairline,
                            lineWidth: isOn ? DS.Line.emphasis : DS.Line.hairline
                        ))
                        .contentShape(shape)
                }
                .buttonStyle(DSPressableButtonStyle())
                .accessibilityLabel("Cup of \(size)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .animation(DS.Motion.press, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

private struct CupYearChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .dsFont(DS.Typography.callout)
                .fontWeight(.medium)
                .monospacedDigit()
                .foregroundStyle(isOn ? DS.Palette.accentInk : DS.Palette.textPrimary)
                .padding(.horizontal, DS.Spacing.s)
                .frame(minHeight: 44)
                .background(Capsule().fill(DS.Palette.surface))
                .overlay(Capsule().strokeBorder(
                    isOn ? DS.Palette.accent : DS.Palette.hairline,
                    lineWidth: isOn ? DS.Line.emphasis : DS.Line.hairline
                ))
                .contentShape(.capsule)
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Quieter than the series' button: a neutral capsule that reads on the muted card.
/// Loud, it's the brand blue, like any main button.
private struct CupButtonStyle: ButtonStyle {
    let isLoud: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(DS.Typography.button)
            .foregroundStyle(isLoud ? DS.Palette.onAccent : DS.Palette.accentInk)
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .background(Capsule().fill(isLoud ? DS.Palette.accent : DS.Palette.surface))
            .overlay(Capsule().strokeBorder(isLoud ? .clear : DS.Palette.hairline, lineWidth: DS.Line.hairline))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? DS.Opacity.pressed : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

#Preview {
    NavigationStack { TournamentScreen() }
}
