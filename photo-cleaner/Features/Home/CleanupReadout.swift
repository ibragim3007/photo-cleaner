import SwiftUI

/// Home's headline: the one figure the screen is about — what's still worth freeing.
/// «Можно освободить / 340 МБ» while there's something to do, «Всё чисто» after.
/// Without a `standing` it's a placeholder of the same size.
struct CleanupReadout: View {
    let standing: CleanupStanding?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DS.Spacing.xxs) {
                caption
                    .dsFont(DS.Typography.caption)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(DS.Palette.textSecondary)

            headline
                .dsFont(DS.Typography.display)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .redacted(reason: standing == nil ? .placeholder : [])
        .animation(DS.Motion.standard, value: standing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(standing.map(accessibilityText) ?? "")
    }

    private var caption: Text {
        guard let standing, standing.isClean else { return Text("You can free up") }
        return standing.freed > 0 ? Text("\(DS.Format.bytes(standing.freed)) freed") : Text("Nothing to clean up")
    }

    private var headline: Text {
        guard let standing else { return Text(verbatim: "000 MB") }
        return standing.isClean ? Text("All clean") : Text(standing.reclaimableFormatted)
    }

    private func accessibilityText(_ standing: CleanupStanding) -> String {
        if standing.isClean { return String(localized: "All clean") }
        if standing.freed > 0 {
            return String(localized: "You can free up \(standing.reclaimableFormatted), \(standing.percent) cleaned")
        }
        return String(localized: "You can free up \(standing.reclaimableFormatted)")
    }
}

#Preview {
    VStack(spacing: DS.Spacing.l) {
        CleanupReadout(standing: nil)
        CleanupReadout(standing: CleanupStanding(reclaimable: 2_400_000_000, freed: 0))
        CleanupReadout(standing: CleanupStanding(reclaimable: 2_400_000_000, freed: 1_100_000_000))
        CleanupReadout(standing: CleanupStanding(reclaimable: 0, freed: 3_500_000_000))
    }
    .padding()
}
