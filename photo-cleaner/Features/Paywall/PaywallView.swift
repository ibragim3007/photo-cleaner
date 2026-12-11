import SwiftUI

/// «Photo Cleaner Премиум»: what Premium unlocks, shown as a sheet.
/// The headline follows what brought the user here; `unsortedCount` makes it personal.
struct PaywallView: View {
    let source: PaywallSource
    /// Photos (or videos, for the video sources) still waiting to be swiped, when known.
    var unsortedCount: Int?
    /// Called after Premium turns on, before the sheet closes.
    var onUnlock: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var premium = PremiumAccess.shared
    @State private var limits = SwipeLimits.shared
    @State private var isWorking = false
    @State private var note: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: DS.Spacing.xl) {
                    hero
                        .dsAppear(index: 0)
                    headline
                        .dsAppear(index: 1)
                    benefits
                        .dsAppear(index: 2)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xxxl)
                .padding(.bottom, DS.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            actions
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .background { DSAuroraBackground() }
        .presentationDragIndicator(.hidden)
        .onAppear { PaywallAnalytics.shown(source) }
    }

    // MARK: Hero

    private var hero: some View {
        ZStack {
            Circle()
                .fill(DS.Swatch.gold.gradient)
                .frame(width: 132, height: 132)
                .blur(radius: 40)
                .opacity(0.45)
            DSGlyphView(glyph: .gem, size: 64, weight: 0.07, style: AnyShapeStyle(.white))
                .frame(width: 116, height: 116)
                .dsGlossy(.gold, radius: 38)
                .overlay { DSShine(sweep: 1.3, rest: 2.6).clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous)) }
        }
        .accessibilityHidden(true)
    }

    private var headline: some View {
        VStack(spacing: DS.Spacing.xs) {
            Text("Photo Cleaner Премиум")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.Tint.amber)
            Text(title)
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var title: String {
        switch source {
        case .dailyLimit, .dailyDone, .videoLimit, .videoDone: "Снимите дневной лимит"
        case .period: "Разбирайте по периодам"
        case .similar: "Откройте все похожие"
        case .home: "Чистите без лимитов"
        }
    }

    private var isAboutVideos: Bool {
        source == .videoLimit || source == .videoDone
    }

    private var subtitle: String {
        if let unsortedCount, unsortedCount > 0 {
            let count = unsortedCount.formatted(.number.locale(DS.Format.locale))
            let noun = if isAboutVideos {
                DS.Format.plural(unsortedCount, "неразобранное видео", "неразобранных видео", "неразобранных видео")
            } else if source == .similar {
                DS.Format.plural(unsortedCount, "похожее фото", "похожих фото", "похожих фото")
            } else {
                DS.Format.plural(unsortedCount, "неразобранное фото", "неразобранных фото", "неразобранных фото")
            }
            return "В галерее ещё \(count) \(noun). С Премиум — без ограничений"
        }
        if source == .home {
            return "Свайпы, видео, похожие и любые месяцы — сколько хотите"
        }
        return "Чистите галерею в своём темпе — без ограничений"
    }

    // MARK: Benefits

    private var benefits: some View {
        VStack(spacing: 0) {
            BenefitRow(
                symbol: "infinity",
                swatch: .ocean,
                title: "Без дневного лимита",
                detail: "Фото и видео сколько хотите, а не \(limits.freeDaily) фото и \(limits.freeVideoDaily) видео в день"
            )
            divider
            BenefitRow(
                symbol: "calendar",
                swatch: .grape,
                title: "Неделя, месяц и любой месяц",
                detail: "Разбирайте свежие фото или прошлые поездки по отдельности"
            )
            divider
            BenefitRow(
                symbol: "square.stack.3d.up.fill",
                swatch: .lagoon,
                title: "Все дубликаты и похожие",
                detail: "Чистите все группы сразу, а не \(limits.freeSimilarGroups) в день"
            )
            divider
            BenefitRow(
                symbol: "flame.fill",
                swatch: .sunset,
                title: "Цель на день остаётся",
                detail: "\(limits.premiumGoal) фото в день — ориентир для серии, а не стена"
            )
        }
        .padding(.vertical, DS.Spacing.xxs)
        .dsSurface()
    }

    private var divider: some View {
        Rectangle()
            .fill(DS.Palette.hairline)
            .frame(height: 1)
            .padding(.leading, 68)
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: DS.Spacing.s) {
            if let note {
                Text(note)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            Button(action: purchase) {
                ZStack {
                    Text("Попробовать Премиум")
                        .opacity(isWorking ? 0 : 1)
                    if isWorking {
                        ProgressView().tint(.white)
                    }
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: .grape, shines: true))
            .disabled(isWorking)

            Button(action: restore) {
                Text("Восстановить покупки")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .padding(.vertical, DS.Spacing.xxs)
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
            .disabled(isWorking)
        }
        .animation(DS.Motion.standard, value: note)
    }

    private var closeButton: some View {
        Button {
            DSHaptics.shared.play(.tap)
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(DS.Palette.surfaceMuted.opacity(0.8)))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .padding(DS.Spacing.m)
        .accessibilityLabel("Закрыть")
    }

    private func purchase() {
        guard premium.canPurchase else {
            note = "Покупки появятся в ближайшем обновлении"
            return
        }
        run { await premium.purchase() }
    }

    private func restore() {
        run { await premium.restore() }
    }

    private func run(_ work: @escaping () async -> Bool) {
        DSHaptics.shared.play(.tap)
        isWorking = true
        note = nil
        Task {
            let isOn = await work()
            isWorking = false
            if isOn {
                DSHaptics.shared.play(.save)
                PaywallAnalytics.purchased(source)
                onUnlock()
                dismiss()
            } else {
                note = "Покупок не найдено"
            }
        }
    }
}

// MARK: - Benefit row

private struct BenefitRow: View {
    let symbol: String
    let swatch: DS.Swatch
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .dsGlossy(swatch, radius: DS.Radius.m)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.s)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Лимит") {
    PaywallView(source: .dailyLimit, unsortedCount: 8_340)
}

#Preview("Период") {
    PaywallView(source: .period)
}
