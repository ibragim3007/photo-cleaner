import SwiftUI
import Photos
import UIKit

// MARK: - Toolbar button

/// Toolbar pill: today's portion as a ring, the chosen period and "12 из 50".
/// Opens the period panel.
struct SwipePeriodButton: View {
    let period: SwipePeriod
    let quota: DailySwipeQuota
    /// Today's number of the card on top (or of the last one swiped when none is up).
    let position: Int
    let isOpen: Bool
    let action: () -> Void

    /// "12 из 50"; past Premium's goal just "62 фото".
    private var countText: String {
        if quota.canCollectGift, quota.limit == 0 { return "подарок ждёт" }
        return position > quota.limit ? "\(position) фото" : "\(position) из \(quota.limit)"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                DSMiniRing(progress: quota.progress, swatch: .ocean, lineWidth: 3.5)
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(period.shortTitle)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(DS.Palette.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(DS.Palette.textSecondary)
                            .rotationEffect(.degrees(isOpen ? -180 : 0))
                    }
                    Text(countText)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(position)))
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            .padding(.leading, 2)
            .padding(.trailing, DS.Spacing.xxs)
            .animation(.snappy, value: position)
            .animation(DS.Motion.press, value: isOpen)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityLabel("\(period.title). Сегодня \(countText)")
        .accessibilityHint("Выбрать период")
    }
}

// MARK: - Panel

/// Drop-down panel: quick periods on top, then every month by year,
/// and today's portion at the bottom.
struct SwipePeriodPanel: View {
    let selection: SwipePeriod
    let catalog: SwipePeriodCatalog?
    let quota: DailySwipeQuota
    /// Without Premium, dated periods show a lock and open the paywall.
    let isPremium: Bool
    let maxHeight: CGFloat
    let thumbnail: (PHAsset, CGSize) async -> UIImage?
    let onSelect: (SwipePeriod) -> Void

    private let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.l) {
                    quickRow
                    if let catalog {
                        if catalog.months.isEmpty {
                            Text("В медиатеке нет фото с датой")
                                .dsFont(DS.Typography.callout)
                                .foregroundStyle(DS.Palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Spacing.l)
                        }
                        ForEach(Array(catalog.years.enumerated()), id: \.element.year) { index, entry in
                            yearSection(entry.year, months: entry.months)
                                .dsAppear(index: index + 1)
                        }
                    } else {
                        skeleton
                    }
                }
                .padding(DS.Spacing.s)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            // Hugs short lists, scrolls long ones.
            .frame(maxHeight: max(0, maxHeight - 64))
            .fixedSize(horizontal: false, vertical: true)

            footer
        }
        .background {
            shape
                .fill(DS.Palette.surface)
                .shadow(color: .black.opacity(0.22), radius: 30, y: 16)
        }
        .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: 1) }
        .clipShape(shape)
    }

    // MARK: Quick periods

    private var quickRow: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(Array(SwipePeriod.quick.enumerated()), id: \.element) { index, period in
                QuickPeriodTile(
                    period: period,
                    stats: catalog?.stats(for: period),
                    isSelected: selection == period,
                    isLocked: isLocked(period)
                ) { onSelect(period) }
                .dsAppear(index: index)
            }
        }
    }

    private func isLocked(_ period: SwipePeriod) -> Bool {
        period.requiresPremium && !isPremium
    }

    // MARK: Months

    private func yearSection(_ year: Int, months: [SwipePeriodCatalog.Month]) -> some View {
        let total = months.reduce(0) { $0 + $1.stats.total }
        return VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(String(year))
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.Swatch.ocean.gradient)
                Spacer()
                Text("\(total.formatted(.number.locale(DS.Format.locale))) фото")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.top, DS.Spacing.xxs)
            .accessibilityAddTraits(.isHeader)

            ForEach(months) { month in
                MonthRow(
                    month: month,
                    isSelected: selection == month.period,
                    isLocked: isLocked(month.period),
                    thumbnail: thumbnail
                ) { onSelect(month.period) }
            }
        }
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(DS.Palette.surfaceMuted)
                .frame(width: 64, height: 20)
                .padding(.horizontal, DS.Spacing.xs)
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: DS.Spacing.s) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(DS.Palette.surfaceMuted)
                        .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(DS.Palette.surfaceMuted).frame(width: 110, height: 12)
                        Capsule().fill(DS.Palette.surfaceMuted).frame(width: 160, height: 10)
                    }
                    Spacer()
                }
                .padding(DS.Spacing.xs)
                .overlay { DSShine(sweep: 1.2, rest: 0.4).clipped() }
            }
        }
        .accessibilityLabel("Считаем фото")
    }

    // MARK: Today

    private var footerTitle: String {
        if quota.isPremium {
            return quota.isGoalReached ? "Сегодня: \(quota.used) фото" : "Цель: \(quota.used) из \(quota.limit)"
        }
        return "Сегодня: \(quota.used) из \(quota.limit)"
    }

    private var footer: some View {
        HStack(spacing: DS.Spacing.s) {
            DSMiniRing(progress: quota.progress, swatch: .ocean, lineWidth: 4)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text(footerTitle)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Group {
                    if quota.isExhausted {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text("Новый подарок \(DS.Format.countdown(to: quota.renewsAt, from: context.date))")
                        }
                    } else if quota.isPremium {
                        Text(quota.isGoalReached ? "Цель на сегодня выполнена" : "Ещё \(quota.remaining) до цели")
                    } else if let gift = quota.pendingGift {
                        Text("Подарок ждёт: ещё \(gift.daily) свайпов")
                    } else if quota.reserve > 0 {
                        Text("Ещё \(quota.remaining) · из них \(quota.reserve) бонусных")
                    } else {
                        Text("Ещё \(quota.remaining) на сегодня")
                    }
                }
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
            }

            Spacer(minLength: 0)

            if quota.streak > 0 {
                SwipeStreakChip(days: quota.streak, compact: true)
            }
        }
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.s)
        .background(DS.Palette.surfaceMuted.opacity(0.6))
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.hairline).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Quick tile

private struct QuickPeriodTile: View {
    let period: SwipePeriod
    let stats: SwipePeriodStats?
    let isSelected: Bool
    let isLocked: Bool
    let action: () -> Void

    private var swatch: DS.Swatch {
        switch period {
        case .lastWeek: .sunset
        case .lastMonth: .grape
        default: .ocean
        }
    }

    private var symbol: String {
        switch period {
        case .lastWeek: "7.circle.fill"
        case .lastMonth: "30.circle.fill"
        default: "shuffle.circle.fill"
        }
    }

    private var title: String {
        switch period {
        case .lastWeek: "Неделя"
        case .lastMonth: "Месяц"
        default: "Все фото"
        }
    }

    private var detail: String {
        guard let stats else { return " " }
        if stats.total == 0 { return "нет фото" }
        if stats.isDone { return "разобрано" }
        return "осталось \(stats.remaining.formatted(.number.locale(DS.Format.locale)))"
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: symbol)
                        .font(.system(size: 26, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(swatch.gradient))
                    Spacer(minLength: 0)
                    if isLocked {
                        PremiumLockBadge(size: 22)
                    } else if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(Circle().fill(.white.opacity(0.25)))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Spacer(minLength: DS.Spacing.s)
                Text(title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? DS.Palette.textOnColor : DS.Palette.textPrimary)
                Text(detail)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? DS.Palette.textOnColor.opacity(0.85) : DS.Palette.textSecondary)
                    .redacted(reason: stats == nil ? .placeholder : [])
            }
            .padding(DS.Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .background {
                if !isSelected {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(swatch.gradient.opacity(0.14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(swatch.glow.opacity(0.14), lineWidth: 1)
                        }
                }
            }
            .modifier(SelectedGloss(swatch: swatch, isOn: isSelected))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        .accessibilityLabel("\(period.title), \(detail)\(isLocked ? ", Премиум" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SelectedGloss: ViewModifier {
    let swatch: DS.Swatch
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.dsGlossy(swatch, radius: 20)
        } else {
            content
        }
    }
}

// MARK: - Month row

private struct MonthRow: View {
    let month: SwipePeriodCatalog.Month
    let isSelected: Bool
    let isLocked: Bool
    let thumbnail: (PHAsset, CGSize) async -> UIImage?
    let action: () -> Void

    @State private var cover: UIImage?
    @Environment(\.displayScale) private var displayScale

    private var stats: SwipePeriodStats { month.stats }

    private var isCurrentMonth: Bool {
        let now = Calendar.current.dateComponents([.year, .month], from: .now)
        return now.year == month.year && now.month == month.month
    }

    private var detail: String {
        let total = "\(stats.total.formatted(.number.locale(DS.Format.locale))) фото"
        if stats.isDone { return "\(total) · всё разобрано" }
        if stats.remaining == stats.total { return total }
        return "\(total) · осталось \(stats.remaining.formatted(.number.locale(DS.Format.locale)))"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                coverView

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.Spacing.xs) {
                        Text(DS.Format.monthName(month.month))
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                        if isCurrentMonth {
                            Text("сейчас")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DS.Swatch.ocean.gradient))
                        }
                    }
                    Text(detail)
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textSecondary)
                }

                Spacer(minLength: 0)

                if isLocked {
                    PremiumLockBadge()
                } else if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, DS.Swatch.ocean.gradient)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    DSMiniRing(progress: stats.reviewedShare, swatch: .ocean, lineWidth: 3)
                        .frame(width: 24, height: 24)
                }
            }
            .padding(DS.Spacing.xs)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isSelected ? DS.Palette.accent.opacity(0.12) : .clear)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(DS.Palette.accent.opacity(0.35), lineWidth: 1)
                        }
                    }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityLabel("\(DS.Format.monthName(month.month)) \(month.year), \(detail)\(isLocked ? ", Премиум" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var coverView: some View {
        let side: CGFloat = 50
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ZStack {
            shape.fill(DS.Palette.surfaceMuted)
            if let cover {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFill()
                    .frame(width: side, height: side)
                    .saturation(stats.isDone ? 0.2 : 1)
                    .transition(.opacity)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: 1) }
        .task(id: stats.cover?.localIdentifier) {
            guard let asset = stats.cover else { return }
            let pixels = CGSize(width: side * displayScale, height: side * displayScale)
            let image = await thumbnail(asset, pixels)
            withAnimation(.easeOut(duration: 0.2)) { cover = image }
        }
    }
}

// MARK: - Streak

/// "🔥 3 дня подряд" — days in a row with at least one swipe.
struct SwipeStreakChip: View {
    let days: Int
    var compact = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .font(.system(size: compact ? 13 : 16, weight: .bold))
                .foregroundStyle(DS.Swatch.sunset.gradient)
                .symbolEffect(.bounce, options: .nonRepeating, value: days)
            Text(compact ? "\(days)" : "\(days) \(DS.Format.plural(days, "день", "дня", "дней")) подряд")
                .font(.system(size: compact ? 14 : 16, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DS.Palette.Tint.sunset)
        }
        .padding(.horizontal, compact ? DS.Spacing.xs : DS.Spacing.s)
        .padding(.vertical, compact ? 5 : DS.Spacing.xs)
        .background {
            Capsule()
                .fill(DS.Swatch.sunset.gradient.opacity(0.14))
                .overlay(Capsule().strokeBorder(DS.Swatch.sunset.glow.opacity(0.25), lineWidth: 1))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Серия: \(days) \(DS.Format.plural(days, "день", "дня", "дней")) подряд")
    }
}
