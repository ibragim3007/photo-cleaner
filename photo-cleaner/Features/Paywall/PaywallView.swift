import SwiftUI

/// «CleanMe Премиум», built on the user's own numbers. A sheet everywhere but
/// onboarding, where it's a page of the flow (`onClose`) and has pages of its own,
/// built around the user's photos (`OnboardingPaywall`). The one that opens by itself on launch
/// greets the user with their photos too (`PaywallWelcomeBack`).
///
/// 1. **Main** — how much the gallery could give back, two plans side by side, one button.
/// 2. **Gift** — on every third launch (2, 5, 8…), closing the paywall brings a gift box
///    (`PaywallGiftStage`). Opened, it gives the month for five minutes, with a countdown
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
    /// Photos (or videos, for the video sources) still waiting to be swiped, when known.
    var unsortedCount: Int?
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var access = PhotoManager.shared.currentAuthorization()
    /// Opened without full access: numbers handed in were measured on a part of the gallery.
    @State private var openedLocked = false
    @State private var premium = PremiumAccess.shared
    @State private var stage = Stage.main
    @State private var numbers: PaywallInsights?
    @State private var shownBytes: Double = 0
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
    /// «Другие предложения» are up, in onboarding or on launch.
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
                } else if source == .launch {
                    PaywallWelcomeBack(numbers: numbers, reclaimable: reclaimable) { planFooter }
                        .transition(.opacity)
                } else {
                    mainStage
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 1.03)),
                            removal: .opacity.combined(with: .scale(scale: 0.94))
                        ))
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
            if insights != nil, !openedLocked { return countUp() }
            let measured = isOnboarding ? await PaywallInsights.measureOnboarding() : await PaywallInsights.measure()
            withAnimation(DS.Motion.standard) { numbers = measured }
            countUp()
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

    /// Onboarding and launch: one offer, the best one, so there's nothing to weigh up. The rest is behind a quiet link.
    private var planFooter: some View {
        VStack(spacing: DS.Spacing.xs) {
            if let best = offer?.best {
                PaywallPlanRow(plan: best)
                planTerms(best)
            } else {
                PaywallPlanRow.placeholder
                    .accessibilityHidden(true)
            }

            VStack(spacing: DS.Spacing.xs) {
                if !showsOtherPlans { noteView }
                if let best = offer?.best {
                    purchaseButton(title: planButtonTitle(best), plan: best)
                } else {
                    offerPlaceholder
                }
            }
            .padding(.top, DS.Spacing.xs)

            if let offer, offer.paywallPlans.count > 1 { otherPlansButton }
            legalLinks
        }
        .animation(DS.Motion.standard, value: note)
        .animation(DS.Motion.standard, value: offer?.offeringID)
        .sheet(isPresented: $showsOtherPlans, onDismiss: resetChoice) { otherPlansSheet }
    }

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

    /// «Отменить можно в любой момент», or what comes after the free days.
    private func planTerms(_ plan: PremiumPlan) -> some View {
        Text(plan.introText == nil ? String(localized: "Cancel anytime") : plan.termsText)
            .dsFont(DS.Typography.caption)
            .foregroundStyle(DS.Palette.textSecondary)
            .multilineTextAlignment(.center)
            .contentTransition(.opacity)
    }

    private func planButtonTitle(_ plan: PremiumPlan) -> String {
        if plan.hasFreeTrial { return String(localized: "Start for Free") }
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

    // MARK: - Main

    private var mainStage: some View {
        VStack(spacing: 0) {
            topRow
            ScrollView {
                VStack(spacing: DS.Spacing.xl) {
                    if let numbers, hasFindings {
                        findingsHero(numbers)
                        ClutterBreakdown(categories: numbers.categories)
                            .dsAppear(index: 3)
                        if let gain = numbers.visibleGain {
                            GainComparison(gain: gain)
                                .dsAppear(index: 8)
                        }
                    } else if let storage = numbers?.storage {
                        storageHero(storage)
                        benefits
                            .dsAppear(index: 3)
                    } else {
                        plainHero
                        benefits
                            .dsAppear(index: 3)
                    }
                    // At the largest text sizes the plans would push everything else off
                    // the screen: they scroll, only the button stays pinned.
                    if typeSize.isAccessibilitySize { plans }
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.s)
                .padding(.bottom, DS.Spacing.l)
                .animation(DS.Motion.standard, value: hasFindings)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            // What scrolls under the plans fades out instead of being cut.
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [DS.Palette.background.opacity(0), DS.Palette.background],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: DS.Spacing.xl)
                .allowsHitTesting(false)
            }

            mainFooter
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
        }
    }

    /// Level with the cross and clear of it: nothing scrolls under the way out.
    private var topRow: some View {
        ZStack {
            if let context {
                contextPill(context)
            } else if hasFindings, let storage = numbers?.storage {
                StorageChip(storage: storage, mode: .alarm)
            }
        }
        .dsAppear(index: 0)
        .frame(maxWidth: .infinity, minHeight: Self.closeSize)
        .padding(.horizontal, DS.Spacing.m + Self.closeSize + DS.Spacing.xs)
        .padding(.top, DS.Spacing.m)
        .padding(.bottom, DS.Spacing.xs)
    }

    private static let closeSize: CGFloat = 32

    /// Why the paywall is up, when it came from a limit.
    private var context: String? {
        let waiting = unsortedCount.flatMap { $0 > 0 ? $0 : nil }
        switch source {
        case .dailyLimit, .dailyDone:
            return waiting.map { String(localized: "Today's limit is used up · \($0) more photos") } ?? String(localized: "Today's limit is used up")
        case .videoLimit, .videoDone:
            return waiting.map { String(localized: "Today's limit is used up · \($0) more videos") } ?? String(localized: "Today's limit is used up")
        case .similar:
            return waiting.map { String(localized: "\($0) more similar photos are locked") } ?? String(localized: "The other groups are locked")
        case .period:
            return String(localized: "Periods are available with Premium")
        case .similarDelete, .junkDelete, .tournamentDelete:
            return waiting.map { String(localized: "\($0) photos marked · deleting is in Premium") } ?? String(localized: "Deleting is available with Premium")
        case .videoDelete:
            return waiting.map { String(localized: "\($0) videos marked · deleting is in Premium") } ?? String(localized: "Deleting is available with Premium")
        case .compress:
            let left = CompressCredits.shared.balance
            return left > 0
                ? String(localized: "\(left) free left · compress as much as you want with Premium")
                : String(localized: "No free compressions left today")
        case .home, .onboarding, .launch:
            return nil
        }
    }

    private func contextPill(_ text: String) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .dsFont(DS.Typography.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(DS.Palette.textSecondary)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs)
        .background(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous).fill(DS.Palette.surfaceMuted))
    }

    /// «11 ГБ можно освободить» — counted up, big and blue.
    private func findingsHero(_ numbers: PaywallInsights) -> some View {
        VStack(spacing: DS.Spacing.s) {
            // Without a reason on top, the chip is up there instead.
            if context != nil, let storage = numbers.storage {
                StorageChip(storage: storage, mode: .alarm)
                    .dsAppear(index: 0)
            }

            VStack(spacing: DS.Spacing.xxs) {
                // The sum also holds compression and Live Photos — not junk, but space.
                Text("You can free up")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textSecondary)
                CountingBytesText(bytes: shownBytes)
                    .font(.system(size: 72, weight: .heavy, design: .rounded))
                    .tracking(-2)
                    .foregroundStyle(DS.Palette.accentInk)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("That's room for ≈\u{00A0}\(numbers.photosWorth) new photos")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .dsAppear(index: 1)
            .accessibilityElement(children: .combine)
        }
    }

    /// Nothing scanned yet: lead with how full the iPhone is.
    private func storageHero(_ storage: DeviceStorage) -> some View {
        VStack(spacing: DS.Spacing.l) {
            StorageGauge(storage: storage)
                .dsAppear(index: 1)
            VStack(spacing: DS.Spacing.xs) {
                Text(storage.usedFraction > 0.7 ? "Your iPhone is almost full" : "Clean without limits")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Only \(storage.freeFormatted) left. Premium finds and clears the clutter before you run out of space")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .dsAppear(index: 2)
        }
    }

    private var plainHero: some View {
        VStack(spacing: DS.Spacing.l) {
            DSGlyphView(glyph: .gem, size: 56, weight: 0.08, color: DS.Swatch.gold.onFill)
                .frame(width: 104, height: 104)
                .dsTile(.gold, radius: DS.Radius.xl)
                .accessibilityHidden(true)
                .dsAppear(index: 1)
            Text("Clean without limits")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .multilineTextAlignment(.center)
                .dsAppear(index: 2)
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            benefit("infinity", "No daily limits")
            benefit("square.on.square.fill", "All duplicates and similar photos")
            benefit("play.rectangle.fill", "Videos and photos from any month")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.m)
        .dsSurface()
    }

    private func benefit(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(DS.Palette.accentInk)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.s + 2, style: .continuous)
                        .fill(DS.Palette.accentSoft)
                )
            Text(text)
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)
        }
    }

    private var mainFooter: some View {
        VStack(spacing: DS.Spacing.s) {
            if !typeSize.isAccessibilitySize {
                plans
                    .padding(.top, DS.Spacing.m)
                    .padding(.bottom, DS.Spacing.xxs)
            }
            noteView
            if let selectedPlan {
                purchaseButton(
                    title: hasFindings ? String(localized: "Free Up \(DS.Format.bytes(reclaimable))") : String(localized: "Remove Limits"),
                    plan: selectedPlan
                )
                trialTerms(selectedPlan)
            } else {
                offerPlaceholder
            }
            legalLinks
        }
        .animation(DS.Motion.standard, value: note)
        .animation(DS.Motion.standard, value: offer?.offeringID)
        .animation(DS.Motion.standard, value: selectedPlan?.id)
    }

    /// The two plans side by side; one plan takes the whole row.
    @ViewBuilder
    private var plans: some View {
        if let offer, typeSize.isAccessibilitySize {
            VStack(spacing: DS.Spacing.s) {
                ForEach(offer.paywallPlans) { plan in
                    PaywallPlanRow(plan: plan, saving: offer.saving(of: plan), isSelected: selectedPlan?.id == plan.id) {
                        select(plan)
                    }
                }
            }
            .transition(.opacity)
        } else if let offer {
            HStack(spacing: DS.Spacing.s) {
                ForEach(offer.paywallPlans) { plan in
                    PaywallPlanTile(
                        plan: plan,
                        saving: offer.saving(of: plan),
                        isSelected: selectedPlan?.id == plan.id
                    ) {
                        select(plan)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity)
        } else {
            HStack(spacing: DS.Spacing.s) {
                PaywallPlanTilePlaceholder()
                PaywallPlanTilePlaceholder()
            }
            .accessibilityHidden(true)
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

    /// «3 дня бесплатно, затем 599 ₽ в неделю» — only for a free trial, which the plans and
    /// the button don't spell out. Otherwise the price is on screen already: no extra line.
    @ViewBuilder
    private func trialTerms(_ plan: PremiumPlan) -> some View {
        // With the plans scrolled away at the largest text sizes, the price stays by the button.
        if plan.introText != nil || (typeSize.isAccessibilitySize && stage == .main) {
            Text(plan.termsText)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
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
                // The five minutes start once the offer can be read.
                giftDeadline = .now + TimeInterval(PaywallSchedule.giftLifetime.components.seconds)
                revealClose(after: 1.6)
            }
        ) {
            noteView
            purchaseButton(title: giftButtonTitle(gift), plan: gift)
            trialTerms(gift)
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

    private func countUp() {
        guard hasFindings else { return }
        withAnimation(.easeOut(duration: 1.4).delay(0.25)) { shownBytes = Double(reclaimable) }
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

#Preview("Неделя + год") {
    PaywallView(source: .home, insights: .demo, previewOffer: .demo)
}

#Preview("Только память") {
    PaywallView(source: .dailyLimit, unsortedCount: 8_340, insights: .storageOnly, previewOffer: .demo)
}

#Preview("Тёмная") {
    PaywallView(source: .similar, unsortedCount: 120, insights: .demo, previewOffer: .demo)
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
