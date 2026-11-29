import SwiftUI

/// Free / total space on the device volume.
struct DeviceStorage: Equatable {
    let free: Int64
    let total: Int64

    var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, 1 - Double(free) / Double(total)))
    }

    var freeFormatted: String {
        let gb = Double(free) / 1_000_000_000
        let digits = gb < 10 ? 1 : 0
        return "\(gb.formatted(.number.precision(.fractionLength(digits)))) ГБ"
    }

    static func current() -> DeviceStorage? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard
            let values = try? url.resourceValues(forKeys: keys),
            let free = values.volumeAvailableCapacityForImportantUsage,
            let total = values.volumeTotalCapacity
        else { return nil }
        return DeviceStorage(free: free, total: Int64(total))
    }
}

/// Compact glass capsule: usage ring + free space.
struct StorageChip: View {
    let storage: DeviceStorage

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ZStack {
                Circle()
                    .stroke(DS.Palette.textTertiary.opacity(0.35), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: storage.usedFraction)
                    .stroke(
                        AngularGradient(colors: DS.Swatch.ocean.colors, center: .center),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 16, height: 16)

            (Text(storage.freeFormatted).foregroundStyle(DS.Palette.textPrimary)
                + Text(" свободно").foregroundStyle(DS.Palette.textSecondary))
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Свободно \(storage.freeFormatted)")
    }
}
