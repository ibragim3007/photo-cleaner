import SwiftUI

// MARK: - Counting number

/// A byte figure that counts up when its value animates: «0 МБ» → «11 ГБ».
struct CountingBytesText: View, Animatable {
    var bytes: Double

    var animatableData: Double {
        get { bytes }
        set { bytes = newValue }
    }

    var body: some View {
        Text(DS.Format.bytes(Int64(bytes)))
            .monospacedDigit()
    }
}

// MARK: - Clutter breakdown

/// What the clutter is made of: one stacked bar, then a row per kind with its share.
struct ClutterBreakdown: View {
    let categories: [PaywallInsights.Category]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grows = false

    private var total: Int64 { max(1, categories.reduce(0) { $0 + $1.bytes }) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            bar
            VStack(spacing: DS.Spacing.s) {
                ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                    row(category)
                        .dsAppear(index: 4 + index)
                }
            }
        }
        .padding(DS.Spacing.m)
        .dsSurface()
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.85).delay(0.35)) { grows = true }
        }
    }

    /// Segments sized by bytes, filling in from the left: one bar, rounded only at its ends,
    /// the segments meeting edge to edge.
    private var bar: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(categories) { category in
                    let share = CGFloat(Double(category.bytes) / Double(total))
                    Rectangle()
                        .fill(category.swatch.fill)
                        .frame(width: max(6, geo.size.width * share))
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
            .clipShape(Capsule())
            .mask(alignment: .leading) {
                Rectangle().frame(width: grows ? geo.size.width : 0)
            }
        }
        .frame(height: 14)
        .background(Capsule().fill(DS.Palette.surfaceMuted))
        .accessibilityHidden(true)
    }

    private func row(_ category: PaywallInsights.Category) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: category.symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(category.swatch.ink)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.s + 2, style: .continuous)
                        .fill(category.swatch.soft)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(category.title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(category.detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }

            Spacer(minLength: DS.Spacing.xs)

            Text(DS.Format.bytes(category.bytes))
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Storage gauge

/// Big usage ring for when nothing's been scanned yet: «87% занято».
struct StorageGauge: View {
    let storage: DeviceStorage

    @State private var fills = false

    private let side: CGFloat = 176
    private let line: CGFloat = 16

    private var swatch: DS.Swatch { storage.usedFraction > 0.7 ? .delete : .ocean }

    var body: some View {
        ZStack {
            Circle()
                .stroke(DS.Palette.surfaceMuted, lineWidth: line)
            Circle()
                .trim(from: 0, to: fills ? storage.usedFraction : 0)
                .stroke(swatch.fill, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))

            VStack(spacing: 0) {
                Text(storage.usedPercent)
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("занято")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .frame(width: side, height: side)
        .onAppear {
            withAnimation(.spring(response: 1.1, dampingFraction: 0.85).delay(0.2)) { fills = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Занято \(storage.usedPercent) памяти")
    }
}

// MARK: - Plan tile

/// One of the paywall's two plans, side by side with the other. The price that gets charged
/// is the biggest number on the tile; what a week costs comes under it, smaller.
struct PaywallPlanTile: View {
    let plan: PremiumPlan
    /// How much cheaper a week is than on the other plan: 0.91 for the year.
    let saving: Double
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text(plan.period.title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(isSelected ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                    Spacer(minLength: DS.Spacing.xs)
                    radio
                }
                .padding(.bottom, DS.Spacing.s)

                Text(plan.priceText)
                    .font(.system(.title2, design: .rounded, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(plan.period.billingSuffix)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                // Kept for the week too (hidden), so both tiles stand the same height.
                Text("\(plan.weeklyPriceText) в неделю")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, DS.Spacing.xxs)
                    .opacity(plan.period == .week ? 0 : 1)
                    .accessibilityHidden(plan.period == .week)
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .fill(isSelected ? DS.Palette.accentSoft : DS.Palette.surface)
            }
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .strokeBorder(
                        isSelected ? DS.Palette.accent : DS.Palette.hairline,
                        lineWidth: isSelected ? DS.Line.emphasis : DS.Line.hairline
                    )
            }
            .overlay(alignment: .top) {
                if isDiscounted {
                    Text("Выгода \(DS.Format.reduction(saving).dropFirst())")
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Swatch.keep.onFill)
                        .padding(.horizontal, DS.Spacing.s)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(DS.Swatch.keep.fill))
                        .offset(y: -11)
                }
            }
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .animation(DS.Motion.standard, value: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Below a percent there's nothing to show off.
    private var isDiscounted: Bool { saving >= 0.01 }

    private var radio: some View {
        ZStack {
            Circle()
                .strokeBorder(DS.Palette.stroke, lineWidth: DS.Line.emphasis)
                .opacity(isSelected ? 0 : 1)
            Circle()
                .fill(DS.Palette.accent)
                .scaleEffect(isSelected ? 1 : 0.3)
                .opacity(isSelected ? 1 : 0)
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(DS.Palette.onAccent)
                .scaleEffect(isSelected ? 1 : 0.2)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: 22, height: 22)
    }
}

/// Where the tiles stand while the plans load: same size, quiet.
struct PaywallPlanTilePlaceholder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
            .fill(DS.Palette.surfaceMuted)
            .frame(maxWidth: .infinity)
            .frame(height: 132)
    }
}

// MARK: - Gift

/// The gift month: what it costs, and what it saves against paying by the week.
struct PaywallGiftCard: View {
    let plan: PremiumPlan
    /// The paywall's shorter plan, to compare a week against; `nil` to skip the comparison.
    let reference: PremiumPlan?

    private var saving: Double { reference.map(plan.saving(against:)) ?? 0 }

    var body: some View {
        HStack(alignment: .center, spacing: DS.Spacing.m) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(plan.period.title)
                    .dsFont(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.textPrimary)
                if let reference, saving >= 0.01 {
                    Text("\(plan.weeklyPriceText) в неделю вместо \(reference.weeklyPriceText)")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                } else {
                    Text(plan.period.billingSuffix.capitalizedFirst)
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            Spacer(minLength: DS.Spacing.xs)
            VStack(alignment: .trailing, spacing: DS.Spacing.xxs) {
                Text(plan.priceText)
                    .font(.system(.title2, design: .rounded, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if saving >= 0.01 {
                    Text(DS.Format.reduction(saving))
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(DS.Swatch.keep.onFill)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(DS.Swatch.keep.fill))
                }
            }
        }
        .padding(DS.Spacing.m)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(DS.Palette.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .strokeBorder(DS.Swatch.gold.fill, lineWidth: DS.Line.emphasis)
        }
        .accessibilityElement(children: .combine)
    }
}

/// «Сгорит через 04:59», ticking. Turns red in the last minute.
struct PaywallGiftCountdown: View {
    let deadline: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(deadline.timeIntervalSince(context.date).rounded(.up)))
            let urgent = left < 60
            HStack(spacing: DS.Spacing.xs) {
                Image(systemName: "timer")
                    .font(.system(size: 13, weight: .bold))
                Text("Сгорит через \(String(format: "%02d:%02d", left / 60, left % 60))")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .foregroundStyle(urgent ? DS.Swatch.delete.onFill : DS.Palette.textPrimary)
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.xs + 2)
            .background(Capsule().fill(urgent ? DS.Swatch.delete.fill : DS.Palette.surfaceMuted))
            .animation(DS.Motion.standard, value: left)
            .accessibilityLabel("Предложение сгорит через \(left / 60) мин \(left % 60) с")
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Before / after

/// Free space now against after the cleanup: a short red bar grows into a long green one.
struct FreeSpaceComparison: View {
    let storage: DeviceStorage
    let reclaimable: Int64

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grows = false

    private var after: Int64 { storage.free + reclaimable }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Text("Свободно на iPhone")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)
            bar(label: "Сейчас", bytes: storage.free, swatch: .delete, delay: 0.6)
            bar(label: "После", bytes: after, swatch: .keep, delay: 0.9)
        }
        .padding(DS.Spacing.m)
        .dsSurface()
        .onAppear { grows = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Свободно сейчас \(DS.Format.bytes(storage.free)), после чистки \(DS.Format.bytes(after))")
    }

    private func bar(label: String, bytes: Int64, swatch: DS.Swatch, delay: Double) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Text(label)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 56, alignment: .leading)
            GeometryReader { geo in
                let share = CGFloat(Double(bytes) / Double(max(1, after)))
                Capsule()
                    .fill(swatch.fill)
                    .frame(width: grows ? max(10, geo.size.width * share) : 10)
                    .animation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.8).delay(delay), value: grows)
            }
            .frame(height: 12)
            Text(DS.Format.bytes(bytes))
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: 70, alignment: .trailing)
        }
    }
}
