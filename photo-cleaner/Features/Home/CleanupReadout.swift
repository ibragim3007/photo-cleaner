import SwiftUI

/// Home's header readout: a ring of cleanup progress + what's still worth freeing.
/// «Можно освободить 340 МБ» while there's something to do, «Всё чисто» after.
struct CleanupReadout: View {
    let standing: CleanupStanding

    private var ringColor: Color {
        standing.isClean ? DS.Palette.Tint.keep : DS.Palette.accentInk
    }

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ring
            text
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .animation(DS.Motion.standard, value: standing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(DS.Palette.surfacePressed, lineWidth: 3)
            Circle()
                .trim(from: 0, to: standing.progress)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 16, height: 16)
    }

    private var text: Text {
        if standing.isClean {
            return Text("All clean").foregroundStyle(DS.Palette.textPrimary)
        }
        let amount = Text(standing.reclaimableFormatted).foregroundStyle(DS.Palette.textPrimary)
        return Text("You can free up \(amount)").foregroundStyle(DS.Palette.textSecondary)
    }

    var accessibilityText: String {
        if standing.isClean { return String(localized: "All clean") }
        if standing.freed > 0 {
            return String(localized: "You can free up \(standing.reclaimableFormatted), \(standing.percent) cleaned")
        }
        return String(localized: "You can free up \(standing.reclaimableFormatted)")
    }
}

#Preview {
    VStack(spacing: DS.Spacing.l) {
        CleanupReadout(standing: CleanupStanding(reclaimable: 2_400_000_000, freed: 0))
        CleanupReadout(standing: CleanupStanding(reclaimable: 2_400_000_000, freed: 1_100_000_000))
        CleanupReadout(standing: CleanupStanding(reclaimable: 0, freed: 3_500_000_000))
    }
    .padding()
}
