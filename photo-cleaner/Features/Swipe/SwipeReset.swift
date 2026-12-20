import SwiftUI

/// What «Начать заново» would undo in a swipe deck, counted for the confirmation sheet.
struct SwipeResetSummary: Equatable {
    var kept = 0
    var delete = 0
    var compress = 0
    /// Swipes that undo could still take back (they're forgotten too).
    var swiped = 0

    var isEmpty: Bool { kept == 0 && delete == 0 && compress == 0 && swiped == 0 }
}

// MARK: - Toolbar

/// Round-arrow button in the deck's toolbar. Shown only when there is something to reset.
struct SwipeResetToolbarButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            DSHaptics.shared.play(.tap)
            action()
        } label: {
            DSGlyphView(glyph: .restart, size: 19, weight: 0.1, color: DS.Palette.textSecondary)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Start Over")
        .accessibilityHint("Resets your swipe progress")
    }
}

// MARK: - Link

/// Quiet link under a finished deck: the same reset as the toolbar button.
struct SwipeResetLink: View {
    let action: () -> Void

    var body: some View {
        Button {
            DSHaptics.shared.play(.tap)
            action()
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                DSGlyphView(glyph: .restart, size: 15, weight: 0.12, color: DS.Palette.textSecondary)
                Text("Start Over")
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(DS.Palette.textSecondary)
            .padding(.horizontal, DS.Spacing.m)
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityHint("Resets your swipe progress")
    }
}

// MARK: - Sheet

/// «Начать заново?»: exactly what goes back into the deck, and that nothing gets deleted.
struct SwipeResetSheet: View {
    let summary: SwipeResetSummary
    /// What the deck holds.
    let media: SwipeMediaKind
    let swatch: DS.Swatch
    let onConfirm: () -> Void

    @State private var height: CGFloat = 520
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            DSGlyphBadge(glyph: .restart, swatch: swatch, size: 64)
                .padding(.top, DS.Spacing.xs)

            VStack(spacing: DS.Spacing.xs) {
                Text("Start Over?")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(media == .photos
                     ? "The deck will start from the very beginning. Your photos stay in your library, and nothing gets deleted."
                     : "The deck will start from the very beginning. Your videos stay in your library, and nothing gets deleted.")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.title) { index, row in
                        if index > 0 {
                            Rectangle()
                                .fill(DS.Palette.hairline)
                                .frame(height: 1)
                                .padding(.leading, 52)
                        }
                        ResetRow(row: row)
                    }
                }
                .padding(.vertical, DS.Spacing.xxs)
                .background(DS.Palette.surfaceMuted, in: RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous).strokeBorder(DS.Palette.hairline))
            }

            VStack(spacing: DS.Spacing.s) {
                Button("Start Over") {
                    dismiss()
                    onConfirm()
                }
                .buttonStyle(.dsPrimary)
                Button("Cancel") { dismiss() }
                    .buttonStyle(.dsPlain)
            }
            .padding(.top, DS.Spacing.xs)
        }
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.top, DS.Spacing.xl)
        .padding(.bottom, DS.Spacing.m)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.sheet)
    }

    fileprivate struct Row {
        enum Icon { case symbol(String), glyph(DSGlyph) }
        let icon: Icon
        let swatch: DS.Swatch
        let title: String
        let detail: String
    }

    private var rows: [Row] {
        var rows: [Row] = []
        if summary.kept > 0 {
            rows.append(Row(icon: .symbol("checkmark"), swatch: .keep, title: String(localized: "Kept"),
                            detail: String(localized: "Back in the deck · \(summary.kept)")))
        }
        if summary.delete > 0 {
            rows.append(Row(icon: .glyph(.trash), swatch: .delete, title: String(localized: "Marked for deletion"),
                            detail: String(localized: "Marks will be cleared · \(summary.delete)")))
        }
        if summary.compress > 0 {
            rows.append(Row(icon: .glyph(.squeeze), swatch: .grape, title: String(localized: "Marked for compression"),
                            detail: String(localized: "Marks will be cleared · \(summary.compress)")))
        }
        if rows.isEmpty, summary.swiped > 0 {
            rows.append(Row(icon: .symbol("arrow.uturn.backward"), swatch: .ocean, title: String(localized: "Already viewed"),
                            detail: String(localized: "Back in the deck · \(summary.swiped)")))
        }
        return rows
    }
}

private struct ResetRow: View {
    let row: SwipeResetSheet.Row

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            Group {
                switch row.icon {
                case .symbol(let name):
                    Image(systemName: name)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(row.swatch.ink)
                case .glyph(let glyph):
                    DSGlyphView(glyph: glyph, size: 17, weight: 0.11, color: row.swatch.ink)
                }
            }
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous).fill(row.swatch.soft))

            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(row.detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs + 2)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Reset — photos") {
    Color.clear.sheet(isPresented: .constant(true)) {
        SwipeResetSheet(summary: .init(kept: 214, delete: 37, compress: 5), media: .photos, swatch: .ocean) {}
    }
}
