import SwiftUI

/// First-launch flow: welcome → features → privacy → photo access → library report → ten swipes on the
/// user's own photos → Premium → notifications → the home screen.
/// Without photo access (or photos) the swipes are skipped and Premium comes right after.
/// Closed halfway (iOS does that when access changes in Settings), it carries on from `OnboardingProgress`.
struct OnboardingView: View {
    /// `UserDefaults` flag: the flow was finished once. Launch with `-resetOnboarding` (Debug) to see it again.
    static let completedKey = "onboarding.completed"

    let onFinish: () -> Void

    @State private var step: OnboardingStep = .launchStep
    /// The library report's numbers, for the paywall; nil without photo access (it measures then).
    @State private var paywallInsights: PaywallInsights?
    /// Freed by the time the report was counted: more than that, and its numbers are out of date.
    @State private var freedAtReport = CleanupProgress.freedBytes

    var body: some View {
        VStack(spacing: 0) {
            if step.showsProgress {
                OnboardingProgressBar(current: step.progressIndex, count: OnboardingStep.progressCount)
                    .onboardingTopBar()
                    .transition(.opacity)
            }

            ZStack {
                page
                    .id(step)
                    .transition(.onboardingPage)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OnboardingBackground())
        .animation(.easeInOut(duration: 0.3), value: step)
        .onAppear {
            // Closed on photo access, open on the report: access was turned on in Settings meanwhile.
            guard step == .library, OnboardingProgress().saved == .photos else { return }
            OnboardingAnalytics.photoAccessAnswered(PhotoManager.shared.currentAuthorization(), .settings)
            OnboardingProgress().save(.library)
        }
        .onChange(of: step, initial: true) { _, step in OnboardingAnalytics.shown(step) }
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome:
            OnboardingWelcomePage { go(to: .features) }
        case .features:
            OnboardingFeaturesPage { go(to: .privacy) }
        case .privacy:
            // Right before the access prompt: the photos never leave the iPhone.
            OnboardingPrivacyPage { go(to: .photos) }
        case .photos:
            // The report and the swipes need the library: without access both are skipped.
            OnboardingPhotosPage {
                if PhotoManager.shared.currentAuthorization().isGranted {
                    go(to: .library)
                } else {
                    // Photo access stays the saved step: turned on in Settings from the paywall,
                    // it still leads to the report that was skipped.
                    showPaywall(savesStep: false)
                }
            }
        case .library:
            OnboardingLibraryPage { hasPhotos, insights in
                paywallInsights = insights
                freedAtReport = CleanupProgress.freedBytes
                if hasPhotos { go(to: .tour) } else { showPaywall() }
            }
        case .tour:
            // The real «Свайп фото», dealing just the try-out's cards; its «Продолжить» opens Premium.
            NavigationStack {
                PhotoSwipeScreen(tour: OnboardingTour(onFinish: {
                    // Something was deleted: the paywall measures again instead of repeating the old sum.
                    if CleanupProgress.freedBytes != freedAtReport { paywallInsights = nil }
                    showPaywall()
                }))
            }
        case .paywall:
            // A page of the flow, not a sheet: closed or bought, it hands over to notifications.
            PaywallView(source: .onboarding, insights: paywallInsights, onClose: { go(to: .notifications) })
        case .notifications:
            OnboardingNotificationsPage {
                OnboardingProgress().clear()
                OnboardingAnalytics.finished()
                onFinish()
            }
        }
    }

    private func go(to next: OnboardingStep, savesStep: Bool = true) {
        DSHaptics.shared.play(.tap)
        if savesStep { OnboardingProgress().save(next) }
        Task { @MainActor in step = next }
    }

    /// Premium next; someone who already has it goes straight on.
    private func showPaywall(savesStep: Bool = true) {
        let isPremium = PremiumAccess.shared.isPremium
        if isPremium { OnboardingAnalytics.paywallSkipped() }
        go(to: isPremium ? .notifications : .paywall, savesStep: savesStep)
    }
}

// MARK: - Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome, features, privacy, photos, library, tour, paywall, notifications

    /// Steps after the welcome screen show progress along the top.
    /// The stories step draws its own (story segments in the same spot);
    /// the swipes have their own count in the toolbar, and Premium stands apart from the steps.
    var showsProgress: Bool { ![.welcome, .features, .tour, .paywall].contains(self) }

    /// Premium isn't counted: notifications stay the last of the segments.
    static let progressCount = allCases.count - 2
    var progressIndex: Int { self == .notifications ? Self.progressCount - 1 : rawValue - 1 }

    /// Where the flow opens: the welcome screen, or the step it was closed on.
    /// In Debug, `-onboardingStep library` (any case name) jumps straight there.
    static var launchStep: OnboardingStep {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-onboardingStep"), arguments.indices.contains(index + 1),
           let step = allCases.first(where: { "\($0)" == arguments[index + 1] }) {
            return step
        }
        #endif
        return OnboardingProgress().resumeStep(
            access: PhotoManager.shared.currentAuthorization(),
            isPremium: PremiumAccess.shared.isPremium
        )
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

/// One progress segment: a neutral track and a solid brand-blue fill.
struct OnboardingSegment: View {
    /// 0…1.
    let fill: CGFloat

    var body: some View {
        Capsule()
            .fill(DS.Palette.stroke)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(DS.Palette.accent)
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
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }

    private func animateCurrent() {
        withAnimation(.spring(response: 0.7, dampingFraction: 0.9).delay(0.15)) {
            fillsCurrent = true
        }
    }
}

// MARK: - Page transition

extension AnyTransition {
    /// A calm cross-fade in place: the old page goes quickly, the new one fades in
    /// right after — no slide, no scale, no bounce.
    static var onboardingPage: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.12)),
            removal: .opacity.animation(.easeIn(duration: 0.15))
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
