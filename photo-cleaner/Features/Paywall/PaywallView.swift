import SwiftUI

/// «CleanMe Премиум», built on the user's own numbers. A sheet everywhere but
/// onboarding, where it's a page of the flow (`onClose`).
///
/// Two steps:
/// 1. **Main** — how much the gallery could give back, as an infographic, and the full-price week.
/// 2. **Offer** — closing the main step once brings the discounted week and the year.
///    Closing the offer closes the paywall.
struct PaywallView: View {
    let source: PaywallSource
    /// Photos (or videos, for the video sources) still waiting to be swiped, when known.
    var unsortedCount: Int?
    /// Starting numbers, for previews. Measured on appear otherwise.
    var insights: PaywallInsights?
    /// Called after Premium turns on, before the sheet closes.
    var onUnlock: () -> Void = {}
    /// Set when the paywall is a page rather than a sheet: called instead of dismissing,
    /// once it's closed or Premium is on.
    var onClose: (() -> Void)?

    private enum Stage { case main, offer }

    @Environment(\.dismiss) private var dismiss
    @State private var premium = PremiumAccess.shared
    @State private var stage = Stage.main
    @State private var numbers: PaywallInsights?
    @State private var shownBytes: Double = 0
    @State private var showsClose = false
    @State private var selectedPlan = PremiumPlan.yearly
    @State private var isWorking = false
    @State private var note: String?

    var body: some View {
        ZStack {
            switch stage {
            case .main:
                mainStage
                    .transition(.asymmetric(
                        insertion: .opacity,
                        removal: .opacity.combined(with: .scale(scale: 0.94))
                    ))
            case .offer:
                offerStage
                    .transition(.opacity.combined(with: .scale(scale: 1.06)))
            }
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .background { background }
        .presentationDragIndicator(.hidden)
        // The way out of the main step is the cross: it leads to the offer.
        .interactiveDismissDisabled(stage == .main)
        .animation(.spring(response: 0.55, dampingFraction: 0.86), value: stage)
        .onAppear {
            PaywallAnalytics.shown(source)
            numbers = insights
            revealClose(after: 2.2)
        }
        .task {
            guard insights == nil else { return countUp() }
            let measured = await PaywallInsights.measure()
            withAnimation(DS.Motion.standard) { numbers = measured }
            countUp()
        }
    }

    private var hasFindings: Bool { numbers?.hasFindings == true }
    private var reclaimable: Int64 { numbers?.reclaimable ?? 0 }

    // MARK: - Main

    private var mainStage: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: DS.Spacing.xl) {
                    if let context {
                        contextPill(context)
                            .dsAppear(index: 0)
                    }
                    if let numbers, hasFindings {
                        findingsHero(numbers)
                        ClutterBreakdown(categories: numbers.categories)
                            .dsAppear(index: 3)
                        if let storage = numbers.storage {
                            FreeSpaceComparison(storage: storage, reclaimable: numbers.reclaimable)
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
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xxxl + DS.Spacing.s)
                .padding(.bottom, DS.Spacing.l)
                .animation(DS.Motion.standard, value: hasFindings)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            mainFooter
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
        }
    }

    /// Why the paywall is up, when it came from a limit.
    private var context: String? {
        let waiting = unsortedCount.flatMap { $0 > 0 ? $0.formatted(.number.locale(DS.Format.locale)) : nil }
        switch source {
        case .dailyLimit, .dailyDone:
            return waiting.map { "Лимит на сегодня исчерпан · ещё \($0) фото" } ?? "Лимит на сегодня исчерпан"
        case .videoLimit, .videoDone:
            return waiting.map { "Лимит на сегодня исчерпан · ещё \($0) видео" } ?? "Лимит на сегодня исчерпан"
        case .similar:
            return waiting.map { "Ещё \($0) похожих фото закрыты" } ?? "Остальные группы закрыты"
        case .period:
            return "Периоды доступны в Премиум"
        case .similarDelete, .junkDelete:
            return waiting.map { "Отмечено \($0) фото · удаление в Премиум" } ?? "Удаление доступно в Премиум"
        case .videoDelete:
            return waiting.map { "Отмечено \($0) видео · удаление в Премиум" } ?? "Удаление доступно в Премиум"
        case .compress:
            let left = CompressCredits.shared.balance
            return left > 0
                ? "Бесплатно осталось \(left) · сжимайте сколько угодно с Премиум"
                : "Бесплатные сжатия на сегодня кончились"
        case .home, .onboarding:
            return nil
        }
    }

    private func contextPill(_ text: String) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .dsFont(DS.Typography.caption)
        }
        .foregroundStyle(DS.Palette.textSecondary)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs)
        .glassEffect(.regular, in: .capsule)
    }

    /// «11 ГБ можно освободить» — counted up, in hot colors.
    private func findingsHero(_ numbers: PaywallInsights) -> some View {
        VStack(spacing: DS.Spacing.s) {
            if let storage = numbers.storage {
                StorageChip(storage: storage, mode: .alarm)
                    .dsAppear(index: 0)
            }

            VStack(spacing: DS.Spacing.xxs) {
                // Onboarding's sum also holds compression and Live Photos — not junk, but space.
                Text(source == .onboarding ? "Можно освободить" : "В вашей галерее мусор на")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textSecondary)
                CountingBytesText(bytes: shownBytes)
                    .font(.system(size: 72, weight: .heavy, design: .rounded))
                    .tracking(-2)
                    .foregroundStyle(DS.Swatch.sunset.gradient)
                    .shadow(color: DS.Swatch.sunset.glow.opacity(0.35), radius: 18, y: 8)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("Это место для ≈\u{00A0}\(numbers.photosWorth.formatted(.number.locale(DS.Format.locale))) новых фото")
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
                Text(storage.usedFraction > 0.7 ? "Ваш iPhone почти заполнен" : "Чистите без ограничений")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Осталось \(storage.freeFormatted) — Премиум найдёт и уберёт лишнее, пока место не кончилось")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .dsAppear(index: 2)
        }
    }

    private var plainHero: some View {
        VStack(spacing: DS.Spacing.l) {
            DSGlyphView(glyph: .gem, size: 56, weight: 0.07, style: AnyShapeStyle(.white))
                .frame(width: 104, height: 104)
                .dsGlossy(.gold, radius: 34)
                .overlay { DSShine(sweep: 1.3, rest: 2.6).clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous)) }
                .accessibilityHidden(true)
                .dsAppear(index: 1)
            Text("Чистите без ограничений")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .multilineTextAlignment(.center)
                .dsAppear(index: 2)
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            benefit("infinity", "Без дневных лимитов")
            benefit("square.on.square.fill", "Все дубликаты и похожие")
            benefit("play.rectangle.fill", "Видео, скриншоты и любые месяцы")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.m)
        .dsSurface()
    }

    private func benefit(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .dsGlossy(.grape, radius: 10)
            Text(text)
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)
        }
    }

    private var mainFooter: some View {
        VStack(spacing: DS.Spacing.s) {
            noteView
            purchaseButton(
                title: hasFindings ? "Освободить \(DS.Format.bytes(reclaimable))" : "Снять ограничения",
                plan: .weekly
            )
            Text("\(PremiumPlan.weekly.billingText) · Отмена в любой момент")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
            restoreButton
        }
        .animation(DS.Motion.standard, value: note)
    }

    // MARK: - Offer

    private var offerStage: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: DS.Spacing.xl) {
                    offerHero
                    VStack(spacing: DS.Spacing.m) {
                        PaywallPlanCard(plan: .yearly, isSelected: selectedPlan == .yearly, highlight: "Выгоднее всего") {
                            select(.yearly)
                        }
                        .dsAppear(index: 3)
                        PaywallPlanCard(plan: .weeklyOffer, isSelected: selectedPlan == .weeklyOffer) {
                            select(.weeklyOffer)
                        }
                        .dsAppear(index: 4)
                    }
                    .padding(.top, DS.Spacing.xs)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xxxl + DS.Spacing.s)
                .padding(.bottom, DS.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: DS.Spacing.s) {
                noteView
                purchaseButton(title: "Продолжить", plan: selectedPlan)
                Text("\(selectedPlan.billingText) · Отмена в любой момент")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                restoreButton
            }
            .animation(DS.Motion.standard, value: note)
            .animation(DS.Motion.standard, value: selectedPlan)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.s)
        }
    }

    private var offerHero: some View {
        VStack(spacing: DS.Spacing.m) {
            ZStack {
                Circle()
                    .fill(DS.Swatch.gold.gradient)
                    .frame(width: 120, height: 120)
                    .blur(radius: 40)
                    .opacity(0.5)
                Image(systemName: "gift.fill")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, options: .nonRepeating)
                    .frame(width: 100, height: 100)
                    .dsGlossy(.gold, radius: 32)
                    .overlay { DSShine(sweep: 1.2, rest: 2.4).clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous)) }
            }
            .accessibilityHidden(true)
            .dsAppear(index: 0)

            VStack(spacing: DS.Spacing.xs) {
                Text("Подождите!")
                    .dsFont(DS.Typography.overline)
                    .foregroundStyle(DS.Palette.Tint.amber)
                Text("Скидка \(DS.Format.reduction(PremiumPlan.yearly.saving).dropFirst())")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(offerSubtitle)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .dsAppear(index: 1)
        }
    }

    private var offerSubtitle: String {
        hasFindings
            ? "Освободите \(DS.Format.bytes(reclaimable)) за\u{00A0}\(PremiumPlan.yearly.weeklyPriceText) в неделю. Такая цена — только на этом экране"
            : "Премиум за\u{00A0}\(PremiumPlan.yearly.weeklyPriceText) в неделю. Такая цена — только на этом экране"
    }

    private func select(_ plan: PremiumPlan) {
        guard plan != selectedPlan else { return }
        DSHaptics.shared.play(.tap)
        selectedPlan = plan
    }

    // MARK: - Shared pieces

    private var background: some View {
        ZStack {
            DSAuroraBackground()
            // A hot glow behind the number: the clutter is the problem.
            if stage == .main, hasFindings {
                Circle()
                    .fill(DS.Swatch.sunset.glow)
                    .frame(width: 320, height: 320)
                    .blur(radius: 110)
                    .opacity(0.3)
                    .offset(y: -120)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(DS.Motion.standard, value: hasFindings)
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
                    .contentTransition(.numericText())
                    .opacity(isWorking ? 0 : 1)
                if isWorking {
                    ProgressView().tint(.white)
                }
            }
        }
        .buttonStyle(DSPrimaryButtonStyle(shines: true))
        .disabled(isWorking)
    }

    private var restoreButton: some View {
        Button(action: restore) {
            Text("Восстановить покупки")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textTertiary)
                .padding(.vertical, DS.Spacing.xxs)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        .disabled(isWorking)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(DS.Palette.textTertiary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(DS.Palette.surfaceMuted.opacity(0.7)))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .padding(DS.Spacing.m)
        .opacity(showsClose ? 1 : 0)
        .allowsHitTesting(showsClose)
        .animation(.easeOut(duration: 0.4), value: showsClose)
        .accessibilityLabel("Закрыть")
    }

    // MARK: - Actions

    private func revealClose(after delay: Double) {
        showsClose = false
        Task {
            try? await Task.sleep(for: .seconds(delay))
            showsClose = true
        }
    }

    private func countUp() {
        guard hasFindings else { return }
        withAnimation(.easeOut(duration: 1.4).delay(0.25)) { shownBytes = Double(reclaimable) }
    }

    private func close() {
        DSHaptics.shared.play(.tap)
        switch stage {
        case .main:
            note = nil
            stage = .offer
            PaywallAnalytics.offerShown(source)
            revealClose(after: 1.2)
        case .offer:
            PaywallAnalytics.dismissed(source, offer: true)
            leave()
        }
    }

    private func leave() {
        if let onClose { onClose() } else { dismiss() }
    }

    private func purchase(_ plan: PremiumPlan) {
        guard premium.canPurchase else {
            note = "Покупки появятся в ближайшем обновлении"
            return
        }
        run(plan) { await premium.purchase(plan) }
    }

    private func restore() {
        run(nil) { await premium.restore() }
    }

    private func run(_ plan: PremiumPlan?, _ work: @escaping () async -> Bool) {
        DSHaptics.shared.play(.tap)
        isWorking = true
        note = nil
        Task {
            let isOn = await work()
            isWorking = false
            if isOn {
                DSHaptics.shared.play(.save)
                if let plan { PaywallAnalytics.purchased(source, plan: plan) }
                onUnlock()
                leave()
            } else {
                note = "Покупок не найдено"
            }
        }
    }
}

#Preview("Находки") {
    PaywallView(source: .home, insights: .demo)
}

#Preview("Только память") {
    PaywallView(source: .dailyLimit, unsortedCount: 8_340, insights: .storageOnly)
}

#Preview("Тёмная") {
    PaywallView(source: .similar, unsortedCount: 120, insights: .demo)
        .preferredColorScheme(.dark)
}
