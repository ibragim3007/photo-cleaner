import SwiftUI

/// First-launch flow: welcome → features → photo access → notifications → first mode,
/// which then opens as a short try-out (`OnboardingTour`) before the home screen.
/// Calls `onFinish` with the mode the user picked on the last step.
struct OnboardingView: View {
    /// `UserDefaults` flag: the flow was finished once. Launch with `-resetOnboarding` (Debug) to see it again.
    static let completedKey = "onboarding.completed"

    let onFinish: (AppMode) -> Void

    @State private var step: OnboardingStep = .welcome
    @State private var demo = OnboardingDemo()
    @State private var isForward = true
    /// Mode picked on the last step — also tints the background there.
    @State private var pickedMode: AppMode = .swipePhotos

    var body: some View {
        VStack(spacing: 0) {
            if step.showsProgress {
                topBar
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, DS.Spacing.xs)
                    .transition(.opacity.combined(with: .offset(y: -12)))
            }

            ZStack {
                page
                    .id(step)
                    .transition(.onboardingPage(forward: isForward))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OnboardingBackground(swatch: backgroundSwatch))
        .animation(.spring(response: 0.55, dampingFraction: 0.88), value: step)
    }

    private var backgroundSwatch: DS.Swatch {
        switch step {
        case .features: demo.mode.swatch
        case .choose: pickedMode.swatch
        default: step.swatch
        }
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome:
            OnboardingWelcomePage { go(to: .features) }
        case .features:
            OnboardingFeaturesPage(demo: $demo, onBack: { go(to: .welcome) }, onContinue: { go(to: .photos) })
        case .photos:
            OnboardingPhotosPage { go(to: .notifications) }
        case .notifications:
            OnboardingNotificationsPage { go(to: .choose) }
        case .choose:
            OnboardingChoosePage(picked: $pickedMode) { onFinish(pickedMode) }
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: DS.Spacing.s) {
            Button {
                if let previous = step.previous { go(to: previous) }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    // The whole circle takes the tap, not just the icon's strokes.
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Назад")

            OnboardingProgressBar(current: step.progressIndex, count: OnboardingStep.progressCount)
        }
    }

    private func go(to next: OnboardingStep) {
        // Direction first, so the outgoing page already carries the right removal transition.
        isForward = next.rawValue > step.rawValue
        DSHaptics.shared.play(.tap)
        Task { @MainActor in step = next }
    }
}

// MARK: - Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome, features, photos, notifications, choose

    /// Steps after the welcome screen show a back button and progress.
    /// The interactive demo has its own navigation.
    var showsProgress: Bool { self != .welcome && self != .features }

    static let progressCount = allCases.count - 1
    var progressIndex: Int { rawValue - 1 }

    var previous: OnboardingStep? { OnboardingStep(rawValue: rawValue - 1) }

    /// Background glow per step.
    var swatch: DS.Swatch {
        switch self {
        case .welcome, .features: .ocean
        case .photos: .sky
        case .notifications: .grape
        case .choose: .ocean
        }
    }
}

// MARK: - Progress

/// Segmented capsule progress. The current segment fills in with a spring.
struct OnboardingProgressBar: View {
    let current: Int
    let count: Int

    @State private var fillsCurrent = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                GeometryReader { geo in
                    let fraction: CGFloat = index < current ? 1 : (index == current && fillsCurrent ? 1 : 0)
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.Palette.textTertiary.opacity(0.28))
                        Capsule()
                            .fill(DS.Palette.accent)
                            .frame(width: geo.size.width * fraction)
                    }
                }
                .frame(height: 5)
            }
        }
        .onAppear { animateCurrent() }
        .onChange(of: current) { _, _ in
            fillsCurrent = false
            animateCurrent()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Шаг \(current + 1) из \(count)")
    }

    private func animateCurrent() {
        withAnimation(.spring(response: 0.7, dampingFraction: 0.9).delay(0.15)) {
            fillsCurrent = true
        }
    }
}

// MARK: - Page transition

private struct OnboardingPageModifier: ViewModifier {
    let offset: CGFloat
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .offset(x: isActive ? offset : 0)
            .opacity(isActive ? 0 : 1)
            .blur(radius: isActive ? 10 : 0)
            .scaleEffect(isActive ? 0.97 : 1)
    }
}

extension AnyTransition {
    /// Soft slide with blur. Forward pushes from the trailing edge, back from the leading one.
    static func onboardingPage(forward: Bool) -> AnyTransition {
        let distance: CGFloat = 90
        return .asymmetric(
            insertion: .modifier(
                active: OnboardingPageModifier(offset: forward ? distance : -distance, isActive: true),
                identity: OnboardingPageModifier(offset: 0, isActive: false)
            ),
            removal: .modifier(
                active: OnboardingPageModifier(offset: forward ? -distance : distance, isActive: true),
                identity: OnboardingPageModifier(offset: 0, isActive: false)
            )
        )
    }
}

#Preview("Onboarding") {
    OnboardingView { _ in }
}

#Preview("Onboarding — Dark") {
    OnboardingView { _ in }
        .preferredColorScheme(.dark)
}
