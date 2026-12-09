import SwiftUI

/// The try-out right after onboarding: a few cards in the mode picked on the last step,
/// then the usual cleanup, and «Продолжить» leads to the home screen.
struct OnboardingTour {
    /// Cards in the try-out.
    static let cardCount = 10

    /// Ends the try-out on the home screen.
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

/// «3 из 10» over a thin bar in the mode's colors — the deck's place in the toolbar.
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
            Text("\(position) из \(total)")
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(DS.Palette.textPrimary)

            Capsule()
                .fill(DS.Palette.textTertiary.opacity(0.3))
                .frame(width: barWidth, height: 4)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(swatch.gradient)
                        .frame(width: max(4, barWidth * min(1, fraction)), height: 4)
                }
        }
        .animation(.snappy, value: done)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(accessibilityPrefix)\(position) из \(total)")
    }
}

// MARK: - Finish

/// End of the try-out: how many cards were swiped, the mode's usual cleanup
/// (`actions`), and «Продолжить» to the home screen, always in reach at the bottom.
/// «Продолжить» turns into the main button once nothing waits to be confirmed.
struct SwipeTourFinish<Actions: View>: View {
    let mode: AppMode
    let swiped: Int
    /// What was swiped, in a form that works after a number: «фото», «видео».
    let noun: String
    /// Swipes queued something that still waits to be confirmed.
    let hasQueue: Bool
    /// What confirming the queue frees, when the actions don't show it themselves.
    var pending: Int64 = 0
    /// Space already freed in the try-out.
    var freed: Int64 = 0
    var onUndo: (() -> Void)? = nil
    let onContinue: () -> Void
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content
                    // Centered while it fits; scrolls once the actions grow past the screen.
                    .frame(minHeight: geo.size.height)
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

            if let onUndo {
                undoButton(onUndo)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.vertical, DS.Spacing.l)
        .animation(DS.Motion.standard, value: hasQueue)
        .animation(DS.Motion.standard, value: freed)
    }

    // MARK: Hero

    @ViewBuilder
    private var hero: some View {
        if swiped > 0 {
            DSProgressRing(progress: 1, swatch: freed > 0 && !hasQueue ? .keep : mode.swatch, lineWidth: 14) {
                VStack(spacing: 0) {
                    Text("\(swiped)")
                        .font(.system(size: 46, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("\(noun) разобрано")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            .frame(width: 164, height: 164)
            .accessibilityElement(children: .combine)
        } else {
            ModeIllustration(mode: mode, size: 132, showsSparkles: true)
                .padding(DS.Spacing.l)
                .dsGlossy(mode.swatch, radius: 40)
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
            Text(message)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .contentTransition(.opacity)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        if swiped == 0 { return "Здесь пока пусто" }
        if freed > 0 && !hasQueue { return "Место свободно!" }
        return "Вы в теме!"
    }

    // The footer already says where «Продолжить» leads — the message stays on what happened.
    private var message: String {
        if swiped == 0 { return "Новых \(noun) для разбора нет" }
        if hasQueue {
            return pending > 0
                ? "Подтвердите — и освободится \(DS.Format.bytes(pending))"
                : "Осталось подтвердить — и место освободится"
        }
        if freed > 0 { return "Вы освободили \(DS.Format.bytes(freed)) за минуту" }
        return "Теперь вы знаете, как это работает"
    }

    private func undoButton(_ action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.shared.play(.undo)
            withAnimation(DS.Motion.standard) { action() }
        } label: {
            Label("Вернуть последнее \(noun)", systemImage: "arrow.uturn.backward")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: DS.Spacing.xs) {
            Group {
                if hasQueue {
                    Button(action: finish) { continueLabel }
                        .buttonStyle(.dsSecondary)
                } else {
                    Button(action: finish) { continueLabel }
                        .buttonStyle(DSPrimaryButtonStyle(swatch: mode.swatch, shines: true))
                }
            }
            .accessibilityHint("Откроет главный экран")

            Text("Дальше — главный экран со всеми режимами")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textTertiary)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.xs)
        .padding(.bottom, DS.Spacing.xs)
    }

    private var continueLabel: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text("Продолжить")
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
    var title = "Продолжить"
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
            .accessibilityHint("Откроет главный экран")
        } else {
            Button(action: tap) {
                HStack(spacing: DS.Spacing.xs) {
                    Text(title)
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: swatch, shines: true))
            .accessibilityHint("Откроет главный экран")
        }
    }

    private func tap() {
        DSHaptics.shared.play(.tap)
        action()
    }
}

#Preview("Finish — queued") {
    SwipeTourFinish(mode: .swipePhotos, swiped: 10, noun: "фото", hasQueue: true, onUndo: {}, onContinue: {}) {
        Button("Удалить 4 фото") {}
            .buttonStyle(.dsDestructive)
    }
    .background(DSAuroraBackground())
}

#Preview("Finish — freed") {
    SwipeTourFinish(mode: .swipeVideos, swiped: 10, noun: "видео", hasQueue: false, freed: 1_400_000_000, onContinue: {}) {
        EmptyView()
    }
    .background(DSAuroraBackground())
}
