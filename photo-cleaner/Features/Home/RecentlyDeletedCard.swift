import SwiftUI

/// Explains where deleted photos went. Deleting only moves them to «Недавно удалённые»:
/// the space comes back after 30 days, or right away once that album is emptied.
///
///  ┌────────────────────────────────────────────┐
///  │ (◔🗑)  1,2 ГБ ещё на айфоне              ✕ │
///  │        Удалённое 30 дней хранится…         │
///  │  ( Фото › Коллекции › Недавно удалённые )  │
///  │  [           Открыть «Фото»  ↗          ]  │
///  └────────────────────────────────────────────┘
///
/// The ring around the bin is the time left until iOS empties the album by itself.
/// After a trip to «Фото» the button turns into «Готово».
struct RecentlyDeletedCard: View {
    let bytes: Int64
    /// The earliest deletion still waiting there: the ring counts down from it.
    let oldest: Date
    /// The person already went to «Фото» from here — offer «Готово» instead.
    var openedPhotos = false
    let onOpenPhotos: () -> Void
    let onDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private let swatch = DS.Swatch.grape
    private let tint = DS.Palette.Tint.grape
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous) }

    /// Days until iOS clears the oldest of them by itself.
    private var daysLeft: Int {
        let passed = Calendar.current.dateComponents([.day], from: oldest, to: .now).day ?? 0
        return min(30, max(1, 30 - passed))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(alignment: .top, spacing: DS.Spacing.s) {
                badge

                VStack(alignment: .leading, spacing: 3) {
                    title
                    Text("Удалённое 30 дней хранится в «Недавно удалённых». Очистите альбом — и место вернётся сразу")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, DS.Spacing.l)
                .accessibilityElement(children: .combine)
            }

            RecentlyDeletedPath()
            actionButton
        }
        .padding(DS.Spacing.m)
        .background { darkGlow }
        .dsSurface(radius: DS.Radius.l, fill: colorScheme == .dark ? DS.Palette.surfaceMuted : DS.Palette.surface)
        .overlay { darkRim }
        .overlay(alignment: .topTrailing) { closeButton }
    }

    // MARK: Header

    private var title: some View {
        let amount = Text(DS.Format.bytes(bytes)).foregroundStyle(tint)
        return Text("\(amount) ещё на айфоне")
            .dsFont(DS.Typography.headline)
            .foregroundStyle(DS.Palette.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    /// Bin inside a ring that empties as the 30 days run out.
    private var badge: some View {
        ZStack {
            Circle()
                .fill(swatch.gradient.opacity(0.12))
            Circle()
                .stroke(tint.opacity(0.14), lineWidth: 3)
            Circle()
                .trim(from: 0, to: Double(daysLeft) / 30)
                .stroke(swatch.gradient, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            DSGlyphView(glyph: .trash, size: 20, weight: 0.09, style: swatch.gradient)
        }
        .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)
        .accessibilityElement()
        .accessibilityLabel("Айфон сам очистит их через \(daysLeft) \(DS.Format.plural(daysLeft, "день", "дня", "дней"))")
    }

    private var closeButton: some View {
        Button(action: onDone) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(DS.Palette.textPrimary.opacity(colorScheme == .dark ? 0.08 : 0.05)))
                .contentShape(Circle().inset(by: -8))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.88))
        .padding(DS.Spacing.s)
        .accessibilityLabel("Скрыть")
        .accessibilityHint("Подсказка вернётся после следующей очистки")
    }

    // MARK: Action

    private var actionButton: some View {
        Button(action: openedPhotos ? onDone : onOpenPhotos) {
            HStack(spacing: 6) {
                Text(openedPhotos ? "Готово" : "Открыть «Фото»")
                Image(systemName: openedPhotos ? "checkmark" : "arrow.up.right")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(openedPhotos ? DS.Palette.Tint.keep : tint)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Capsule().fill((openedPhotos ? DS.Palette.Tint.keep : tint).opacity(0.12)))
            .contentShape(Capsule())
            .contentTransition(.opacity)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .animation(DS.Motion.standard, value: openedPhotos)
        .accessibilityHint(openedPhotos ? "Скрывает подсказку" : "Открывает приложение «Фото»")
    }

    // MARK: Dark theme lift (same treatment as the recommendation card)

    @ViewBuilder
    private var darkGlow: some View {
        if colorScheme == .dark {
            shape.fill(
                LinearGradient(
                    colors: [swatch.halo.opacity(0.16), swatch.halo.opacity(0)],
                    startPoint: .topLeading,
                    endPoint: UnitPoint(x: 0.7, y: 0.6)
                )
            )
        }
    }

    @ViewBuilder
    private var darkRim: some View {
        if colorScheme == .dark {
            shape.strokeBorder(
                LinearGradient(
                    colors: [tint.opacity(0.55), .white.opacity(0.14), .white.opacity(0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Path in «Фото»

/// Where to find the album, step by step — the same words as in «Фото» on iOS 26:
/// `Фото › Коллекции › Недавно удалённые`. Falls back to plain text when the row doesn't fit.
struct RecentlyDeletedPath: View {
    var tint: Color = DS.Palette.Tint.grape
    @Environment(\.colorScheme) private var colorScheme

    private let steps = ["Фото", "Коллекции", "Недавно удалённые"]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(chipPadding: 10)
            row(chipPadding: 6)
            Text(steps.joined(separator: " › "))
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Путь: \(steps.joined(separator: ", "))")
    }

    private func row(chipPadding: CGFloat) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                let isLast = index == steps.count - 1
                Text(step)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(isLast ? tint : DS.Palette.textPrimary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, chipPadding)
                    .frame(height: 26)
                    .background(
                        Capsule().fill(isLast ? tint.opacity(0.12) : DS.Palette.textPrimary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                    )
            }
        }
    }
}

#Preview("Recently deleted") {
    @Previewable @State var opened = false
    VStack(spacing: DS.Spacing.l) {
        RecentlyDeletedCard(
            bytes: 1_240_000_000,
            oldest: .now.addingTimeInterval(-6 * 86_400),
            openedPhotos: opened,
            onOpenPhotos: { opened = true },
            onDone: { opened = false }
        )
        RecentlyDeletedCard(bytes: 84_000_000, oldest: .now.addingTimeInterval(-25 * 86_400), onOpenPhotos: {}, onDone: {})
    }
    .padding(DS.Spacing.screen)
    .frame(maxHeight: .infinity)
    .dsScreenBackground()
}
