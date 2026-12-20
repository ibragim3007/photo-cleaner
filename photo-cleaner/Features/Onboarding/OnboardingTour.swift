import SwiftUI

/// The try-out inside onboarding: a few cards of the user's own photos, then the usual
/// cleanup, and «Продолжить» goes on with onboarding (Premium, then notifications).
struct OnboardingTour {
    /// Cards in the try-out.
    static let cardCount = 10

    /// Ends the try-out; onboarding carries on.
    let onFinish: () -> Void
}

/// Cards swiped in the try-out; undo gives one back.
struct SwipeTourCount: Equatable {
    let limit: Int
    private(set) var used = 0

    init(limit: Int) { self.limit = limit }

    var remaining: Int { max(0, limit - used) }
    var isOver: Bool { used >= limit }
    /// Number of the card on top, while one is up.
    var position: Int { min(used + 1, limit) }

    mutating func consume() { used = min(limit, used + 1) }
    mutating func refund() { used = max(0, used - 1) }
}

// MARK: - Header

/// «3 из 10» over a thin bar in the mode's color — the deck's place in the toolbar.
struct SwipeCountHeader: View {
    let position: Int
    let total: Int
    /// Cards already swiped — what the bar shows.
    let done: Int
    var swatch: DS.Swatch = .ocean
    var accessibilityPrefix = ""

    private let barWidth: CGFloat = 96

    var body: some View {
        let fraction = total > 0 ? CGFloat(done) / CGFloat(total) : 0
        VStack(spacing: 6) {
            Text("\(position) of \(total)")
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(DS.Palette.textPrimary)

            Capsule()
                .fill(DS.Palette.stroke)
                .frame(width: barWidth, height: 4)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(swatch.fill)
                        .frame(width: max(4, barWidth * min(1, fraction)), height: 4)
                }
        }
        .animation(.snappy, value: done)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(accessibilityPrefix)\(position) of \(total)")
    }
}

// MARK: - Finish

/// End of the try-out: a cheer for what was done, the mode's usual cleanup
/// (`actions`), and a way on with onboarding, always in reach at the bottom:
/// a quiet «Пока не удалять» while the queue waits, the main «Продолжить» once it's done.
struct SwipeTourFinish<Actions: View>: View {
    let mode: AppMode
    let swiped: Int
    /// What was swiped.
    let media: SwipeMediaKind
    /// Swipes queued something that still waits to be confirmed.
    let hasQueue: Bool
    /// What confirming the queue frees — shown on the delete button, so the subtitle steps aside.
    var pending: Int64 = 0
    /// Space already freed in the try-out.
    var freed: Int64 = 0
    let onContinue: () -> Void
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content
                    // Centered while it fits; scrolls once the actions grow past the screen.
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            footer
                .dsAppear(index: 3)
        }
        .sensoryFeedback(.success, trigger: swiped > 0)
    }

    private var content: some View {
        VStack(spacing: DS.Spacing.xl) {
            hero
                .dsAppear(index: 0)

            titles
                .dsAppear(index: 1)

            actions()
                .dsAppear(index: 2)

        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.vertical, DS.Spacing.l)
        .animation(DS.Motion.standard, value: hasQueue)
        .animation(DS.Motion.standard, value: freed)
    }

    // MARK: Hero

    /// A cheer, not a counter: a thumbs-up tile — «вы молодец».
    /// Nothing swiped (an empty library) keeps the mode's own picture.
    @ViewBuilder
    private var hero: some View {
        if swiped > 0 {
            TourCheerIllustration()
        } else {
            ModeIllustration(mode: mode, size: 132)
                .padding(DS.Spacing.l)
                .dsTile(mode.swatch, radius: DS.Radius.xl + DS.Spacing.xs)
                .accessibilityHidden(true)
        }
    }

    private var titles: some View {
        VStack(spacing: DS.Spacing.xs) {
            Text(title)
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.opacity)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        if swiped == 0 { return String(localized: "Nothing here yet") }
        if freed > 0 && !hasQueue { return String(localized: "Space freed up!") }
        return String(localized: "Great job!")
    }

    // The footer already says where «Продолжить» leads — the message stays on what happened.
    /// None while the delete button itself says what it frees.
    private var message: String? {
        if swiped == 0 { return media == .photos ? String(localized: "No new photos to sort") : String(localized: "No new videos to sort") }
        if hasQueue {
            return pending > 0 ? nil : String(localized: "Just confirm and the space will be freed")
        }
        if freed > 0 { return String(localized: "You freed up \(DS.Format.bytes(freed)) in a minute") }
        return String(localized: "Now you know how it works")
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: DS.Spacing.xs) {
            Group {
                if hasQueue {
                    // The queue's buttons are the main actions; this one only walks past them.
                    Button(action: finish) {
                        Text("Don't Delete Yet")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.Palette.textSecondary)
                            .padding(.horizontal, DS.Spacing.l)
                            .frame(minHeight: 48)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
                } else {
                    Button(action: finish) { continueLabel }
                        .buttonStyle(DSPrimaryButtonStyle())
                }
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.xs)
        .padding(.bottom, DS.Spacing.xs)
    }

    private var continueLabel: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text("Continue")
            Image(systemName: "arrow.right")
        }
    }

    private func finish() {
        DSHaptics.shared.play(.tap)
        onContinue()
    }
}

/// «Продолжить» for screens of the try-out that end without a deck
/// (no access, nothing found, «Похожие»): the main button, or a quiet link
/// while something else on the screen is the main action.
struct TourContinueButton: View {
    var swatch: DS.Swatch = .ocean
    var isQuiet = false
    var title = String(localized: "Continue")
    let action: () -> Void

    var body: some View {
        if isQuiet {
            Button(action: tap) {
                HStack(spacing: 6) {
                    Text(title)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .bold))
                }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.horizontal, DS.Spacing.m)
                .frame(minHeight: 44)
                .contentShape(Capsule())
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        } else {
            Button(action: tap) {
                HStack(spacing: DS.Spacing.xs) {
                    Text(title)
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
        }
    }

    private func tap() {
        DSHaptics.shared.play(.tap)
        action()
    }
}

#Preview("Finish — queued") {
    SwipeTourFinish(mode: .swipePhotos, swiped: 10, media: .photos, hasQueue: true, onContinue: {}) {
        Button {} label: { Text(verbatim: "Delete 4 photos") }
            .buttonStyle(.dsDestructive)
    }
    .dsScreenBackground()
}

#Preview("Finish — freed") {
    SwipeTourFinish(mode: .swipeVideos, swiped: 10, media: .videos, hasQueue: false, freed: 1_400_000_000, onContinue: {}) {
        EmptyView()
    }
    .dsScreenBackground()
}
