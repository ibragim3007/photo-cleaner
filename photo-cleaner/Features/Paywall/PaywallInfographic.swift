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
                Text("used")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .frame(width: side, height: side)
        .onAppear {
            withAnimation(.spring(response: 1.1, dampingFraction: 0.85).delay(0.2)) { fills = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(storage.usedPercent) of storage used")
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
                    PaywallPlanRadio(isSelected: isSelected)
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
                Text("\(plan.weeklyPriceText) per week")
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
                    Text("Save \(DS.Format.reduction(saving).dropFirst())")
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Swatch.keep.onFill)
                        .padding(.horizontal, DS.Spacing.s)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(DS.Swatch.keep.fill))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        // Straddles the edge at any text size, clear of the plan's name.
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(height: 0)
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
}

/// The plan's selection mark: an empty ring, or a blue check.
struct PaywallPlanRadio: View {
    let isSelected: Bool

    var body: some View {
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

// MARK: - Before / after

/// Now against after the cleanup, to scale: free space growing, or the library shrinking
/// when the gain would be lost next to plenty of free space.
struct GainComparison: View {
    let gain: PaywallInsights.Gain

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grows = false

    private var isFreeSpace: Bool { if case .freeSpace = gain { true } else { false } }

    private var values: (before: Int64, after: Int64) {
        switch gain {
        case .freeSpace(let before, let after), .library(let before, let after): (before, after)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Text(isFreeSpace ? "Free on iPhone" : "Library size")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)
            bar(label: "Now", bytes: values.before, swatch: .delete, delay: 0.6)
            bar(label: "After", bytes: values.after, swatch: .keep, delay: 0.9)
        }
        .padding(DS.Spacing.m)
        .dsSurface()
        .onAppear { grows = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isFreeSpace
                ? "Free now \(DS.Format.bytes(values.before)), after cleanup \(DS.Format.bytes(values.after))"
                : "Your library will take up \(DS.Format.bytes(values.after)), instead of \(DS.Format.bytes(values.before)) now"
        )
    }

    private func bar(label: LocalizedStringKey, bytes: Int64, swatch: DS.Swatch, delay: Double) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Text(label)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(minWidth: 56, alignment: .leading)
            GeometryReader { geo in
                let share = CGFloat(Double(bytes) / Double(max(1, values.before, values.after)))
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
                .frame(minWidth: 70, alignment: .trailing)
        }
        .lineLimit(1)
    }
}
