import SwiftUI

/// «CleanMe Премиум», built on the user's own numbers. A sheet everywhere but
/// onboarding, where it's a page of the flow (`onClose`) and has pages of its own,
/// built around the user's photos (`OnboardingPaywall`). On launch and from Home it shows their
/// best photos (`PaywallWelcomeBack`); over a locked action, the photos it was about
/// (`PaywallActionPage`).
///
/// 1. **Main** — the user's photos, the yearly plan, one button. The other plans wait in a sheet.
/// 2. **Gift** — on every third launch (2, 5, 8…), closing the paywall brings a gift box
///    (`PaywallGiftStage`). Opened, it gives the month for an hour, with a countdown
///    (see `PaywallSchedule`). When the time is up or it's closed, it's gone until the next
///    gift launch.
///
/// The plans are the packages of the offering RevenueCat made current for this user (an
/// experiment variant while one runs, `default` otherwise); names, prices and periods come
/// from the App Store. Each presentation is reported to RevenueCat once, as an impression.
///
/// Premium cleans the whole gallery, so without full photo access (none, refused or only some
/// photos picked) the plans give way to `PaywallAccessGate` until it's on.
struct PaywallView: View {
    let source: PaywallSource
    /// What the user was about to do, for a paywall over a locked action.
    var subject: PaywallSubject?
    /// Starting numbers, for previews. Measured on appear otherwise.
    var insights: PaywallInsights?
    /// Plans, for previews. Loaded from RevenueCat otherwise.
    var previewOffer: PremiumOffer?
    /// Photo access, for previews. Read from the system otherwise (previews with plans count as full).
    var previewAccess: PhotoAuthorizationState?
    /// Called after Premium turns on, before the sheet closes.
    var onUnlock: () -> Void = {}
    /// Set when the paywall is a page rather than a sheet: called instead of dismissing,
    /// once it's closed or Premium is on.
    var onClose: (() -> Void)?

    private enum Stage { case main, gift }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var access = PhotoManager.shared.currentAuthorization()
    /// Opened without full access: numbers handed in were measured on a part of the gallery.
    @State private var openedLocked = false
    @State private var premium = PremiumAccess.shared
    @State private var stage = Stage.main
    @State private var numbers: PaywallInsights?
    @State private var showsClose = false
    @State private var selectedPlanID: String?
    @State private var isWorking = false
    @State private var note: String?
    @State private var didTrackImpression = false
    @State private var didUnlock = false
    @State private var giftDeadline = Date.distantFuture
    @State private var closeReveal: Task<Void, Never>?
    /// The plans came up: at once, or on the last page in onboarding.
    @State private var showsPlans = false
    /// «Другие предложения» are up.
    @State private var showsOtherPlans = false

    var body: some View {
        ZStack {
            switch stage {
            case .main:
                if needsFullAccess {
                    PaywallAccessGate(status: effectiveAccess, onOpenAccess: openAccess)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if isOnboarding {
                    onboardingStage
                        .transition(.opacity)
                } else if let subject, subject.count > 0 || subject.period != nil {
                    PaywallActionPage(source: source, subject: subject, numbers: numbers) { planFooter }
                        .transition(.opacity)
                } else {
                    PaywallWelcomeBack(numbers: numbers, reclaimable: reclaimable, isGreeting: source == .launch) { planFooter }
                        .transition(.opacity)
                }
            case .gift:
                if let gift = offer?.giftPlan {
                    giftStage(gift)
                        .transition(.opacity.combined(with: .scale(scale: 1.06)))
                }
            }
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .background { background }
        .presentationDragIndicator(.hidden)
        // The way out is the cross: it may lead to the gift.
        .interactiveDismissDisabled()
        .animation(.spring(response: 0.55, dampingFraction: 0.86), value: stage)
        .animation(.spring(response: 0.55, dampingFraction: 0.86), value: needsFullAccess)
        .onAppear {
            showsPlans = !isOnboarding
            openedLocked = needsFullAccess
            PaywallAnalytics.begin()
            if openedLocked {
                PaywallAnalytics.accessGateShown(source, access: effectiveAccess)
            } else {
                PaywallAnalytics.shown(source)
                numbers = insights
            }
            // Nothing to sell behind the gate, so no reason to hold the way out.
            // In onboarding the cross waits for the plans.
            if openedLocked || !isOnboarding { revealClose(after: openedLocked ? 0.8 : 2.2) }
        }
        // Measured once the whole gallery is in view — again, if it only just came into view.
        .task(id: needsFullAccess) {
            guard !needsFullAccess else { return }
            if insights != nil, !openedLocked { return }
            let measured = isOnboarding ? await PaywallInsights.measureOnboarding() : await PaywallInsights.measure()
            withAnimation(DS.Motion.standard) { numbers = measured }
        }
        .task { await loadOffer() }
        // Back from Settings or the iOS prompt with (maybe) a new answer.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { access = PhotoManager.shared.currentAuthorization() }
        }
        .onChange(of: needsFullAccess) { _, isLocked in
            guard !isLocked else { return }
            DSHaptics.shared.play(.save)
            PaywallAnalytics.accessGranted(source)
            PaywallAnalytics.shown(source)
            if isOnboarding { hideClose() }
            trackImpression()
        }
        // A pending purchase that went through, or Premium bought on another device.
        .onChange(of: premium.isPremium) { _, isOn in
            if isOn { unlock() }
        }
    }

    /// The plans on screen: RevenueCat's, or the preview's.
    private var offer: PremiumOffer? { previewOffer ?? premium.offerState.offer }

    private var effectiveAccess: PhotoAuthorizationState {
        previewAccess ?? (previewOffer != nil ? .authorized : access)
    }

    /// Only full access lets Premium do its job; limited is a few photos at best.
    private var needsFullAccess: Bool { effectiveAccess != .authorized }

    private var selectedPlan: PremiumPlan? {
        guard let offer else { return nil }
        let chosen = selectedPlanID.flatMap { id in offer.paywallPlans.first { $0.id == id } }
        return chosen ?? offer.best
    }

    private var isOnboarding: Bool { source == .onboarding }

    private var hasFindings: Bool { numbers?.hasFindings == true }
    /// Rounded as on Home; onboarding repeats its own report to the digit.
    private var reclaimable: Int64 {
        let bytes = numbers?.reclaimable ?? 0
        return isOnboarding ? bytes : CleanupStanding.rounded(bytes)
    }

    // MARK: - Onboarding

    private var onboardingStage: some View {
        OnboardingPaywall(numbers: numbers, onPage: { page in
            PaywallAnalytics.step(page.rawValue, source: source)
            guard page == .plans else { return }
            showsPlans = true
            trackImpression()
            revealClose(after: 1.6)
        }) {
            planFooter
        }
    }

    /// The same everywhere: one offer, the best one, so there's nothing to weigh up. The rest is behind a quiet link.
    private var planFooter: some View {
        VStack(spacing: DS.Spacing.xs) {
            if let best = offer?.best {
                PaywallPlanRow(plan: best)
                planTerms(best)
            } else {
                PaywallPlanRow.placeholder
                    .accessibilityHidden(true)
            }
            if hasOtherPlans { otherPlansButton }

            VStack(spacing: DS.Spacing.xs) {
                if !showsOtherPlans { noteView }
                if let best = offer?.best {
                    purchaseButton(title: planButtonTitle(best), plan: best)
                } else {
                    offerPlaceholder
                }
            }
            // The link brings air of its own.
            .padding(.top, hasOtherPlans ? 0 : DS.Spacing.xs)

            legalLinks
        }
        .animation(DS.Motion.standard, value: note)
        .animation(DS.Motion.standard, value: offer?.offeringID)
        .sheet(isPresented: $showsOtherPlans, onDismiss: resetChoice) { otherPlansSheet }
    }

    private var hasOtherPlans: Bool { (offer?.paywallPlans.count ?? 0) > 1 }

    private var otherPlansButton: some View {
        Button {
            DSHaptics.shared.play(.tap)
            note = nil
            showsOtherPlans = true
            PaywallAnalytics.otherPlansShown(source)
        } label: {
            HStack(spacing: DS.Spacing.xxs) {
                Text("See other plans")
                    .dsFont(DS.Typography.callout)
                    .fontWeight(.semibold)
                if !isOnboarding {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(DS.Palette.accentInk)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, DS.Spacing.m)
            .frame(minHeight: 40)
            .contentShape(Capsule())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        .disabled(isWorking)
    }

    /// Every plan, the best one picked; the purchase goes the same way as on the page.
    @ViewBuilder
    private var otherPlansSheet: some View {
        if let offer, let selectedPlan {
            PaywallPlansSheet(offer: offer, selectedID: selectedPlan.id, onSelect: select) {
                noteView
                purchaseButton(title: planButtonTitle(selectedPlan), plan: selectedPlan)
                planTerms(selectedPlan)
                legalPages
            }
            .interactiveDismissDisabled(isWorking)
            .animation(DS.Motion.standard, value: note)
        }
    }

    /// Back on the page the offer is the best plan again, and so is the sheet's next opening.
    private func resetChoice() {
        selectedPlanID = nil
        note = nil
    }

    /// What comes after the free days; without them the plan's row says it all.
    @ViewBuilder
    private func planTerms(_ plan: PremiumPlan) -> some View {
        if plan.introText != nil {
            Text(plan.termsText)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
        }
    }

    private func planButtonTitle(_ plan: PremiumPlan) -> String {
        if plan.hasFreeTrial { return String(localized: "Start for Free") }
        // Over a locked action the button opens that action.
        switch source {
        case .junkDelete, .similarDelete, .tournamentDelete, .videoDelete: return String(localized: "Unlock Deletion")
        case .similar: return String(localized: "Unlock All")
        case .period, .compress, .dailyLimit, .dailyDone, .videoLimit, .videoDone: return String(localized: "Remove Limits")
        case .home, .launch, .onboarding: break
        }
        return hasFindings ? String(localized: "Free Up \(DS.Format.bytes(reclaimable))") : String(localized: "Remove Limits")
    }

    /// Restore and the legal pages: in a row, or in two where the words are longer.
    private var legalLinks: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Spacing.m) {
                restoreButton
                legalPages
            }
            VStack(spacing: 0) {
                restoreButton
                legalPages
            }
        }
    }

    /// Apple wants them wherever a subscription is sold (guideline 3.1.2).
    private var legalPages: some View {
        HStack(spacing: DS.Spacing.m) {
            if let terms = AppLinks.terms { legalPage("Terms", terms) }
            if let privacy = AppLinks.privacy { legalPage("Privacy", privacy) }
            if let eula = AppLinks.eula { legalPage("EULA", eula) }
        }
        .dsFont(DS.Typography.caption)
        .tint(DS.Palette.textSecondary)
    }

    private func legalPage(_ title: LocalizedStringKey, _ url: URL) -> some View {
        Link(destination: url) {
            Text(title)
                .lineLimit(1)
                .padding(.vertical, DS.Spacing.xxs)
                .contentShape(Rectangle())
        }
    }

    /// While the plans load: a busy button. If they didn't: why, and a retry.
    @ViewBuilder
    private var offerPlaceholder: some View {
        if case .failed(let message) = premium.offerState, previewOffer == nil {
            Button("Try Again") { Task { await loadOffer() } }
                .buttonStyle(.dsPrimary)
            Text(message)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
        } else {
            Button {} label: { ProgressView().tint(DS.Palette.onAccent) }
                .buttonStyle(.dsPrimary)
                .disabled(true)
                .accessibilityLabel("Loading plans")
            Text("Loading plans…")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }

    // MARK: - Gift

    private func giftStage(_ gift: PremiumPlan) -> some View {
        PaywallGiftStage(
            gift: gift,
            reference: offer?.paywallPlans.first { $0.period < gift.period },
            subtitle: giftSubtitle,
            deadline: giftDeadline,
            onOpen: {
                hideClose()
                PaywallAnalytics.giftOpened(source)
            },
            onRevealed: {
                // The hour starts once the offer can be read.
                giftDeadline = .now + TimeInterval(PaywallSchedule.giftLifetime.components.seconds)
                revealClose(after: 1.6)
            }
        ) {
            noteView
            purchaseButton(title: giftButtonTitle(gift), plan: gift)
            planTerms(gift)
            legalPages
        }
        .animation(DS.Motion.standard, value: note)
        // Burns on time: the offer really goes away.
        .task(id: giftDeadline) {
            guard giftDeadline != .distantFuture else { return }
            try? await Task.sleep(for: .seconds(max(0, giftDeadline.timeIntervalSinceNow)))
            guard !Task.isCancelled, stage == .gift, !didUnlock, !isWorking else { return }
            PaywallAnalytics.giftExpired(source)
            leave()
        }
    }

    /// «Забрать за 999 ₽» — the price on the button, so there's nothing to guess.
    private func giftButtonTitle(_ gift: PremiumPlan) -> String {
        gift.introText == nil ? String(localized: "Claim for \(gift.priceText)") : String(localized: "Start for Free")
    }

    private var giftSubtitle: String {
        hasFindings
            ? String(localized: "Free up \(DS.Format.bytes(reclaimable)) and clean without limits.")
            : String(localized: "Every feature, no limits.")
    }

    private func select(_ plan: PremiumPlan) {
        guard plan.id != selectedPlan?.id else { return }
        DSHaptics.shared.play(.tap)
        selectedPlanID = plan.id
    }

    // MARK: - Shared pieces

    private var background: some View {
        DS.Palette.background.ignoresSafeArea()
    }

    @ViewBuilder
    private var noteView: some View {
        if let note {
            Text(note)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private func purchaseButton(title: String, plan: PremiumPlan) -> some View {
        Button { purchase(plan) } label: {
            ZStack {
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    .opacity(isWorking ? 0 : 1)
                if isWorking {
                    ProgressView().tint(DS.Palette.onAccent)
                }
            }
        }
        .buttonStyle(.dsPrimary)
        .disabled(isWorking)
    }

    private var restoreButton: some View {
        Button(action: restore) {
            Text("Restore Purchases")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.vertical, DS.Spacing.xxs)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        .disabled(isWorking)
    }

    private static let closeSize: CGFloat = 32

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: Self.closeSize, height: Self.closeSize)
                .background(Circle().fill(DS.Palette.surfaceMuted))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .padding(DS.Spacing.m)
        .opacity(showsClose ? 1 : 0)
        .allowsHitTesting(showsClose)
        .animation(.easeOut(duration: 0.4), value: showsClose)
        .accessibilityLabel("Close")
    }

    // MARK: - Actions

    private func revealClose(after delay: Double) {
        hideClose()
        closeReveal = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            showsClose = true
        }
    }

    private func hideClose() {
        closeReveal?.cancel()
        showsClose = false
    }

    private func close() {
        DSHaptics.shared.play(.tap)
        switch stage {
        case .main:
            // Closed at the gate: the gift waits for a paywall that can sell it.
            guard !needsFullAccess else {
                PaywallAnalytics.accessGateDismissed(source, access: effectiveAccess)
                return leave()
            }
            let gift = offer?.giftPlan
            guard previewOffer == nil ? PaywallSchedule.shared.claimGift(available: gift != nil) : gift != nil,
                  let gift, let offer
            else {
                PaywallAnalytics.dismissed(source, gift: false)
                return leave()
            }
            note = nil
            giftDeadline = .distantFuture
            stage = .gift
            PaywallAnalytics.giftShown(source, plan: gift, offering: offer.offeringID)
            revealClose(after: 1.2)
        case .gift:
            PaywallAnalytics.dismissed(source, gift: true)
            leave()
        }
    }

    /// The iOS prompt while it can still show; Settings once it can't.
    private func openAccess() {
        DSHaptics.shared.play(.tap)
        guard previewAccess == nil else { return }
        if access == .notDetermined {
            Task { access = await PhotoManager.shared.requestAuthorization() }
        } else if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func leave() {
        if let onClose { onClose() } else { dismiss() }
    }

    private func loadOffer() async {
        guard previewOffer == nil else { return trackImpression() }
        await premium.loadOffer()
        trackImpression()
    }

    /// Once per presentation, as soon as the plans are on screen.
    private func trackImpression() {
        guard !didTrackImpression, showsPlans, !needsFullAccess, let offer else { return }
        didTrackImpression = true
        PaywallAnalytics.plansShown(source, offering: offer.offeringID)
        premium.trackImpression(of: offer)
    }

    private func purchase(_ plan: PremiumPlan) {
        guard let offer else { return }
        guard premium.canPurchase else {
            note = String(localized: "Purchases aren't available in this build")
            return
        }
        let offering = offer.offeringID
        let place: PaywallAnalytics.PurchasePlace = stage == .gift ? .gift : showsOtherPlans ? .otherPlans : .page
        PaywallAnalytics.purchaseTapped(source, plan: plan, offering: offering, place: place)
        begin()
        Task {
            let outcome = await premium.purchase(plan)
            isWorking = false
            switch outcome {
            case .unlocked:
                PaywallAnalytics.purchased(source, plan: plan, offering: offering, place: place)
                unlock()
            case .cancelled:
                PaywallAnalytics.purchaseCancelled(source, plan: plan, offering: offering, place: place)
            case .pending:
                PaywallAnalytics.purchasePending(source, plan: plan, offering: offering, place: place)
                note = String(localized: "Your purchase is awaiting approval. Premium turns on by itself once it goes through")
            case .failed(let message):
                PaywallAnalytics.purchaseFailed(source, plan: plan, offering: offering, place: place)
                note = message
            }
        }
    }

    private func restore() {
        begin()
        Task {
            let outcome = await premium.restore()
            isWorking = false
            switch outcome {
            case .unlocked:
                PaywallAnalytics.restored(source)
                unlock()
            case .nothingFound:
                note = String(localized: "No purchases found")
            case .failed(let message):
                note = message
            }
        }
    }

    private func begin() {
        DSHaptics.shared.play(.tap)
        isWorking = true
        note = nil
    }

    private func unlock() {
        guard !didUnlock else { return }
        didUnlock = true
        DSHaptics.shared.play(.save)
        showsOtherPlans = false
        onUnlock()
        leave()
    }
}

#if DEBUG
#Preview("Неделя + год") {
    PaywallView(source: .home, insights: .demo, previewOffer: .demo)
}

#Preview("Только память") {
    PaywallView(source: .dailyLimit, subject: .demo(for: .dailyLimit), insights: .storageOnly, previewOffer: .demo)
}

#Preview("Тёмная") {
    PaywallView(source: .similar, subject: .demo(for: .similar), insights: .demo, previewOffer: .demo)
        .preferredColorScheme(.dark)
}

#Preview("Неделя + месяц") {
    PaywallView(source: .home, insights: .demo, previewOffer: PremiumOffer(offeringID: "ab_weekly_monthly", plans: [
        .demo("$rc_weekly", .week, 599, "599 ₽"),
        .demo("$rc_monthly", .month, 999, "999 ₽", introText: "3\u{00A0}days free"),
    ]))
}

#Preview("Без полного доступа") {
    PaywallView(source: .onboarding, insights: .demo, previewOffer: .demo, previewAccess: .limited)
}

#Preview("Тарифы загружаются") {
    PaywallView(source: .home, insights: .demo)
}
#endif
