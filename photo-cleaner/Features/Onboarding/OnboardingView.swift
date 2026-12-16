import SwiftUI

/// First-launch flow: welcome → features → photo access → library report → ten swipes on the
/// user's own photos → Premium → notifications → the home screen.
/// Without photo access (or photos) the swipes are skipped and Premium comes right after.
struct OnboardingView: View {
    /// `UserDefaults` flag: the flow was finished once. Launch with `-resetOnboarding` (Debug) to see it again.
    static let completedKey = "onboarding.completed"

    let onFinish: () -> Void

    @State private var step: OnboardingStep = .launchStep
    @State private var isForward = true
    /// The library report's numbers, for the paywall; nil without photo access (it measures then).
    @State private var paywallInsights: PaywallInsights?

    var body: some View {
        VStack(spacing: 0) {
            if step.showsProgress {
                OnboardingProgressBar(current: step.progressIndex, count: OnboardingStep.progressCount)
                    .onboardingTopBar()
                    .transition(.opacity.combined(with: .offset(y: -12)))
            }

            ZStack {
                page
                    .id(step)
                    .transition(.onboardingPage(forward: isForward))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OnboardingBackground())
        .animation(.spring(response: 0.55, dampingFraction: 0.88), value: step)
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome:
            OnboardingWelcomePage { go(to: .features) }
        case .features:
            OnboardingFeaturesPage { go(to: .photos) }
        case .photos:
            // The report and the swipes need the library: without access both are skipped.
            OnboardingPhotosPage {
                if PhotoManager.shared.currentAuthorization().isGranted {
                    go(to: .library)
                } else {
                    showPaywall()
                }
            }
        case .library:
            OnboardingLibraryPage { hasPhotos, insights in
                paywallInsights = insights
                if hasPhotos { go(to: .tour) } else { showPaywall() }
            }
        case .tour:
            // The real «Свайп фото», dealing just the try-out's cards; its «Продолжить» opens Premium.
            NavigationStack {
                PhotoSwipeScreen(tour: OnboardingTour(onFinish: showPaywall))
            }
        case .paywall:
            // A page of the flow, not a sheet: closed or bought, it hands over to notifications.
            PaywallView(source: .onboarding, insights: paywallInsights, onClose: { go(to: .notifications) })
        case .notifications:
            OnboardingNotificationsPage(onContinue: onFinish)
        }
    }

    private func go(to next: OnboardingStep) {
        // Direction first, so the outgoing page already carries the right removal transition.
        isForward = next.rawValue > step.rawValue
        DSHaptics.shared.play(.tap)
        Task { @MainActor in step = next }
    }

    /// Premium next; someone who already has it goes straight on.
    private func showPaywall() {
        go(to: PremiumAccess.shared.isPremium ? .notifications : .paywall)
    }
}

// MARK: - Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome, features, photos, library, tour, paywall, notifications

    /// Steps after the welcome screen show progress along the top.
    /// The stories step draws its own (story segments in the same spot);
    /// the swipes have their own count in the toolbar, and Premium stands apart from the steps.
    var showsProgress: Bool { ![.welcome, .features, .tour, .paywall].contains(self) }

    /// Premium isn't counted: notifications stay the last of the segments.
    static let progressCount = allCases.count - 2
    var progressIndex: Int { self == .notifications ? Self.progressCount - 1 : rawValue - 1 }

    /// Where the flow opens. In Debug, `-onboardingStep library` (any case name) jumps straight there.
    static var launchStep: OnboardingStep {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-onboardingStep"), arguments.indices.contains(index + 1),
           let step = allCases.first(where: { "\($0)" == arguments[index + 1] }) {
            return step
        }
        #endif
        return .welcome
    }
}

// MARK: - Progress

extension View {
    /// Where the progress sits at the top of an onboarding page — the same spot on every step,
    /// so it doesn't jump when the stories step hands over to the next one.
    func onboardingTopBar() -> some View {
        padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.m)
            .padding(.bottom, DS.Spacing.xs)
    }
}

/// One progress segment: a faint track and a solid fill in the text color, so it reads
/// clearly on any of the onboarding glows, in light and dark.
struct OnboardingSegment: View {
    /// 0…1.
    let fill: CGFloat

    var body: some View {
        Capsule()
            .fill(DS.Palette.textPrimary.opacity(0.16))
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(DS.Palette.textPrimary)
                        .frame(width: geo.size.width * min(1, max(0, fill)))
                }
            }
            .frame(height: 4)
    }
}

/// Segmented capsule progress. The current segment fills in with a spring.
struct OnboardingProgressBar: View {
    let current: Int
    let count: Int

    @State private var fillsCurrent = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                OnboardingSegment(fill: index < current ? 1 : (index == current && fillsCurrent ? 1 : 0))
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
    OnboardingView {}
}

#Preview("Onboarding — Dark") {
    OnboardingView {}
        .preferredColorScheme(.dark)
}
