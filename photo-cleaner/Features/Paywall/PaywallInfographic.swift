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

    /// Segments sized by bytes, filling in from the left.
    private var bar: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 3
            let usable = geo.size.width - spacing * CGFloat(max(0, categories.count - 1))
            HStack(spacing: spacing) {
                ForEach(categories) { category in
                    let share = CGFloat(Double(category.bytes) / Double(total))
                    Capsule()
                        .fill(category.swatch.gradient)
                        .frame(width: max(6, usable * share))
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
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
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .dsGlossy(category.swatch, radius: 11)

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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fills = false
    @State private var pulses = false

    private let side: CGFloat = 176
    private let line: CGFloat = 16

    private var swatch: DS.Swatch { storage.usedFraction > 0.7 ? .delete : .ocean }

    var body: some View {
        ZStack {
            Circle()
                .fill(swatch.glow.opacity(pulses ? 0.28 : 0.12))
                .blur(radius: 36)
                .scaleEffect(1.1)

            Circle()
                .stroke(DS.Palette.surfaceMuted, lineWidth: line)
            Circle()
                .trim(from: 0, to: fills ? storage.usedFraction : 0)
                .stroke(
                    AngularGradient(colors: DS.Swatch.amber.colors + swatch.colors, center: .center),
                    style: StrokeStyle(lineWidth: line, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: swatch.glow.opacity(0.45), radius: 10)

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
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { pulses = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Занято \(storage.usedPercent) памяти")
    }
}

// MARK: - Plan card

/// A selectable plan on the offer: name and billing on the left, price per week on the right.
struct PaywallPlanCard: View {
    let plan: PremiumPlan
    let isSelected: Bool
    /// «Выгоднее всего» — shown on the plan we lead with.
    var highlight: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                radio

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.Spacing.xs) {
                        Text(plan.title)
                            .dsFont(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(DS.Format.reduction(plan.saving))
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(DS.Swatch.delete.gradient))
                    }
                    Text(plan.billingText)
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }

                Spacer(minLength: DS.Spacing.xs)

                VStack(alignment: .trailing, spacing: 0) {
                    Text(PremiumPlan.weekly.priceText)
                        .dsFont(DS.Typography.caption)
                        .strikethrough(color: DS.Palette.Tint.delete)
                        .foregroundStyle(DS.Palette.textTertiary)
                    Text(plan.weeklyPriceText)
                        .font(.system(.title2, design: .rounded, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("в неделю")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.s + 2)
            .background {
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .fill(DS.Palette.surface)
                    .shadow(color: isSelected ? DS.Swatch.grape.glow.opacity(0.3) : DS.Palette.shadow, radius: isSelected ? 16 : 10, y: 6)
            }
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .strokeBorder(
                        isSelected ? AnyShapeStyle(DS.Swatch.grape.gradient) : AnyShapeStyle(DS.Palette.hairline),
                        lineWidth: isSelected ? 2.5 : 1
                    )
            }
            .overlay(alignment: .topTrailing) {
                if let highlight {
                    Text(highlight)
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.s)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(DS.Swatch.gold.gradient))
                        .overlay { DSShine(sweep: 1.2, rest: 2.8).clipShape(Capsule()) }
                        .shadow(color: DS.Swatch.gold.glow.opacity(0.4), radius: 6, y: 3)
                        .offset(x: -DS.Spacing.m, y: -11)
                }
            }
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.98))
        .animation(DS.Motion.standard, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var radio: some View {
        ZStack {
            Circle()
                .strokeBorder(DS.Palette.textTertiary.opacity(0.6), lineWidth: 2)
                .opacity(isSelected ? 0 : 1)
            Circle()
                .fill(DS.Swatch.grape.gradient)
                .scaleEffect(isSelected ? 1 : 0.3)
                .opacity(isSelected ? 1 : 0)
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.white)
                .scaleEffect(isSelected ? 1 : 0.2)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: 26, height: 26)
    }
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
                    .fill(swatch.gradient)
                    .shadow(color: swatch.glow.opacity(0.35), radius: 6, y: 2)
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
