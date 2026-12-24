import SwiftUI

/// Where to go from a mode that has nothing left to do.
struct NextMode: Equatable {
    let route: AppRoute
    /// The button's text, as a verb: «Разобрать большие видео».
    let title: String

    /// Home's best suggestion but for the mode itself; then the photos still waiting for a swipe;
    /// then a tournament, for a library that is already in order. `nil` when even that has too few photos.
    static func choose(
        from deck: [HomeRecommendation], excluding current: AppMode, canSwipePhotos: Bool, cupPhotos: Int
    ) -> NextMode? {
        if let best = deck.first(where: { $0.mode != current }) {
            return NextMode(route: AppRoute(mode: best.mode, period: best.kind.period), title: best.title)
        }
        if canSwipePhotos, current != .swipePhotos {
            return NextMode(route: AppRoute(mode: .swipePhotos), title: String(localized: "Sort Photos with Swipes"))
        }
        if cupPhotos >= CupMatch.sizes[0], current != .tournament {
            return NextMode(route: AppRoute(mode: .tournament), title: String(localized: "Hold a Photo Tournament"))
        }
        return nil
    }
}

/// The main button of a mode's empty state: takes the user to `NextMode`, in place of this
/// screen, so «Назад» leads home. Nothing until the library is measured, or with nowhere to go.
struct NextModeButton: View {
    let current: AppMode

    private let advisor = HomeAdvisor.shared
    private let upNext = SwipeUpNext.shared
    @State private var cupPhotos: Int?
    @Environment(\.switchMode) private var switchMode

    init(from current: AppMode) {
        self.current = current
    }

    var body: some View {
        ZStack {
            if let next {
                Button(next.title) {
                    DSHaptics.shared.play(.tap)
                    HomeAnalytics.modeOpened(next.route.mode, from: .emptyMode)
                    advisor.didOpen(next.route.mode)
                    switchMode(next.route)
                }
                .buttonStyle(.dsPrimary)
                .transition(.opacity)
            }
        }
        .animation(DS.Motion.standard, value: next)
        .task {
            advisor.refresh()
            upNext.refresh()
            let estimate = await LibraryMeasurements.shared.cleanupEstimate()
            guard !Task.isCancelled else { return }
            cupPhotos = estimate.library.count - estimate.videos.count - estimate.screenshots.count
        }
    }

    private var next: NextMode? {
        guard advisor.numbers != nil, let hand = upNext.hand, let cupPhotos else { return nil }
        return .choose(
            from: advisor.deck, excluding: current,
            canSwipePhotos: !hand.ids.isEmpty && !DailySwipeQuota.photos.isExhausted,
            cupPhotos: cupPhotos
        )
    }
}

/// Leaves the mode on screen for another one, with Home right behind it.
/// Call it like a function: `switchMode(route)`.
struct SwitchModeAction {
    let perform: (AppRoute) -> Void
    func callAsFunction(_ route: AppRoute) { perform(route) }
}

extension EnvironmentValues {
    @Entry var switchMode = SwitchModeAction(perform: { _ in })
}
