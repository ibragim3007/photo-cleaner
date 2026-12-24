import Photos
import SwiftUI

/// A match, full screen: two photos, one tap. The answer is saved at once; the board only
/// shows it for a beat before the next pair, and the winner's screen closes the match.
struct MatchScreen: View {
    let kind: Tournament.Kind

    @State private var tournament = Tournament.shared
    @State private var images = DuelImages()
    /// What's on the board. Lags behind the match for a moment after an answer.
    @State private var board = Board()
    @State private var picked: Set<String> = []
    @State private var advance: Task<Void, Never>?
    /// The cup's round being announced.
    @State private var announced: Int?
    @State private var isReviewing = false
    @AppStorage("tournament.knowsHowToPick") private var knowsHowToPick = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Board: Equatable {
        var pair: [String] = []
        var upNext: [String] = []
        var champion: String?
        var wins = 0
        /// Shots left in the cup's round.
        var roundSize: Int?
        var played = 0
        var total = 1
        var winner: String?
        /// Shots that lost — a series.
        var lost = 0
        /// The cup's size.
        var cup: Int?
    }

    var body: some View {
        ZStack {
            DS.Palette.background.ignoresSafeArea()
            if let winner = board.winner {
                WinnerView(
                    board: board,
                    asset: tournament.asset(winner),
                    image: images.images[winner],
                    onReview: { isReviewing = true },
                    onNext: startNext,
                    onClose: close
                )
                .id(winner)
                .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.96)))
            } else {
                duel
                    .accessibilityHidden(announced != nil)
                    .transition(.opacity)
            }
            if let announced {
                RoundAnnouncement(size: announced) { endAnnouncement() }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .onAppear { show(current, animated: false) }
        .onChange(of: board) { loadImages() }
        .task(id: announced) {
            guard announced != nil else { return }
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }
            endAnnouncement()
        }
        .sheet(isPresented: $isReviewing) { TournamentReview() }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: DS.Spacing.s) {
            ZStack {
                if board.winner == nil {
                    VStack(spacing: 0) {
                        Text(title)
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text("\(min(board.played + 1, board.total)) of \(board.total)")
                            .dsFont(DS.Typography.caption)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    .transition(.opacity)
                }
                HStack {
                    RoundIconButton(systemName: "xmark", label: String(localized: "Close"), action: close)
                    Spacer()
                    if tournament.canUndo(kind) {
                        RoundIconButton(systemName: "arrow.uturn.backward", label: String(localized: "Undo"), action: undo)
                            .transition(.opacity)
                    }
                }
            }
            .frame(minHeight: DS.Size.iconBadge)

            if board.winner == nil {
                DuelProgress(value: Double(board.played) / Double(max(1, board.total)))
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.vertical, DS.Spacing.xs)
        .background(DS.Palette.background)
        .animation(DS.Motion.standard, value: board)
    }

    private var title: String {
        board.roundSize.map(CupMatch.roundName) ?? String(localized: "Similar shots")
    }

    // MARK: Duel

    private var duel: some View {
        VStack(spacing: DS.Spacing.xs) {
            DuelBoard(
                pair: board.pair,
                champion: board.champion,
                wins: board.wins,
                picked: picked,
                zoomsTogether: kind == .series,
                images: images,
                asset: tournament.asset,
                onPick: pick
            )
            if !knowsHowToPick {
                Text("Tap the better photo, pinch to look closer")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
            if kind == .series {
                Button(action: keepBoth) {
                    Text("Keep Both")
                        .dsFont(DS.Typography.button)
                        .foregroundStyle(DS.Palette.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DSPressableButtonStyle())
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }

    // MARK: Playing

    /// The match as it stands, answers just given included.
    private var current: Board {
        switch kind {
        case .series:
            guard let match = tournament.matches.series else { return Board() }
            let now = match.standing
            return Board(
                pair: now.pair, upNext: Array(now.waiting.prefix(2)),
                champion: now.champion, wins: now.wins,
                played: match.played, total: match.total,
                winner: now.winner, lost: now.lost.count
            )
        case .cup:
            guard let match = tournament.matches.cup else { return Board() }
            let now = match.standing
            return Board(
                pair: now.pair, upNext: now.upNext,
                roundSize: now.roundSize, played: now.playedInRound, total: now.duelsInRound,
                winner: now.winner, cup: match.size
            )
        }
    }

    private func pick(_ id: String) {
        guard picked.isEmpty, announced == nil, board.winner == nil else { return }
        DSHaptics.shared.play(.swipeKeep)
        tournament.pick(id, in: kind)
        light([id])
    }

    private func keepBoth() {
        guard picked.isEmpty, board.winner == nil else { return }
        DSHaptics.shared.play(.swipeSave)
        tournament.keepBoth()
        light(Set(board.pair))
    }

    /// Shows the answer, then what comes after it.
    private func light(_ ids: Set<String>) {
        withAnimation(.easeOut(duration: 0.14)) { picked = ids }
        advance = Task {
            try? await Task.sleep(for: .milliseconds(230))
            guard !Task.isCancelled else { return }
            withAnimation(DS.Motion.standard) { knowsHowToPick = true }
            show(current, animated: true)
        }
    }

    private func show(_ next: Board, animated: Bool) {
        // Nothing to play: the photos are gone.
        guard next.winner != nil || next.pair.count == 2 else { return close() }
        let startsRound = next.winner == nil && next.played == 0 && next.roundSize != board.roundSize
        withAnimation(animated ? DS.Motion.standard : nil) {
            picked = []
            board = next
            if startsRound { announced = next.roundSize }
        }
        if next.winner != nil {
            DSHaptics.shared.play(.save)
        } else if startsRound {
            DSHaptics.shared.play(.deal)
        }
    }

    private func undo() {
        advance?.cancel()
        tournament.undo(kind)
        withAnimation(DS.Motion.standard) {
            picked = []
            announced = nil
            board = current
        }
    }

    private func endAnnouncement() {
        withAnimation(.easeOut(duration: 0.25)) { announced = nil }
    }

    private func startNext() {
        let started = kind == .series ? tournament.startSeries() : tournament.startCup()
        guard started else { return close() }
        // So the first round is announced again.
        board.roundSize = nil
        show(current, animated: true)
    }

    private func close() {
        advance?.cancel()
        tournament.leave(kind)
        dismiss()
    }

    private func loadImages() {
        let ids = board.winner.map { [$0] } ?? board.pair + board.upNext
        images.show(ids, asset: tournament.asset)
    }
}

// MARK: - Parts

/// How far the series or the round has come.
private struct DuelProgress: View {
    let value: Double

    var body: some View {
        Capsule()
            .fill(DS.Palette.surfaceMuted)
            .frame(height: 6)
            .overlay {
                GeometryReader { geo in
                    Capsule()
                        .fill(DS.Palette.accent)
                        .frame(width: max(value > 0 ? 6 : 0, geo.size.width * min(1, value)))
                }
            }
            .accessibilityHidden(true)
    }
}

/// A round muted button in the match's header.
struct RoundIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityLabel(label)
    }
}

/// «1/8 финала · осталось 16 фото» between rounds. A tap skips it.
private struct RoundAnnouncement: View {
    let size: Int
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.xs) {
            Text(CupMatch.roundName(size))
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
            Text("\(size) photos left")
                .dsFont(DS.Typography.body)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(DS.Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Palette.background)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSkip)
        .accessibilityElement(children: .combine)
    }
}
