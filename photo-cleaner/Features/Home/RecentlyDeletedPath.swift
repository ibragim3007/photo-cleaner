import SwiftUI

/// Where to find the album, step by step — the same words as in «Фото» on iOS 26:
/// `Фото › Коллекции › Недавно удалённые`. Falls back to plain text when the row doesn't fit.
struct RecentlyDeletedPath: View {
    var swatch: DS.Swatch = .grape

    private let steps = [String(localized: "Photos", comment: "Photos app tab name"), String(localized: "Collections", comment: "Photos app tab name"), String(localized: "Recently Deleted", comment: "Photos app album name")]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(chipPadding: 10)
            row(chipPadding: 6)
            Text(steps.joined(separator: " › "))
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Path: \(steps.joined(separator: ", "))")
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
                    .foregroundStyle(isLast ? swatch.ink : DS.Palette.textPrimary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, chipPadding)
                    .frame(height: 26)
                    .background(
                        Capsule().fill(isLast ? swatch.soft : DS.Palette.surfaceMuted)
                    )
            }
        }
    }
}
