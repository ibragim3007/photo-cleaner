import SwiftUI

/// Free / total space on the device volume.
struct DeviceStorage: Equatable {
    let free: Int64
    let total: Int64

    var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, 1 - Double(free) / Double(total)))
    }

    var used: Int64 { max(0, total - free) }

    var freeFormatted: String { DS.Format.bytes(free) }
    var usedFormatted: String { DS.Format.bytes(used) }
    var usedPercent: String { "\(Int((usedFraction * 100).rounded()))%" }

    /// Running out: under 10% or under 5 GB free.
    var isLow: Bool { free < 5_000_000_000 || Double(free) < Double(total) * 0.1 }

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

/// Compact flat capsule: usage ring + free or used space.
struct StorageChip: View {
    enum Mode {
        /// Blue ring, «… свободно» (Home).
        case free
        /// Onboarding: always alarming. Low space → «Осталось …», otherwise «… занято · 83%».
        case alarm
    }

    let storage: DeviceStorage
    var mode: Mode = .free

    private var isAlarm: Bool { mode == .alarm }

    var body: some View {
        StorageReadout(storage: storage, mode: mode)
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .background(Capsule().fill(isAlarm ? DS.Swatch.delete.soft : DS.Palette.surface))
            .overlay(
                Capsule().strokeBorder(isAlarm ? DS.Palette.Tint.delete : DS.Palette.hairline, lineWidth: DS.Line.hairline)
            )
    }
}

/// The chip's content without its capsule: usage ring + text.
/// Home puts it into its own pill next to the settings gear.
struct StorageReadout: View {
    let storage: DeviceStorage
    var mode: StorageChip.Mode = .free
    /// Kept for call-site compatibility; the flat style doesn't pulse.
    var pulses = false

    private var isAlarm: Bool { mode == .alarm }
    private var ringColor: Color { isAlarm ? DS.Palette.Tint.delete : DS.Palette.accentInk }
    private var alarmRed: Color { DS.Palette.Tint.delete }

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ring
            text
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(DS.Palette.surfacePressed, lineWidth: 3)
            Circle()
                .trim(from: 0, to: storage.usedFraction)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 16, height: 16)
    }

    private var text: Text {
        switch mode {
        case .free:
            let free = Text(storage.freeFormatted).foregroundStyle(DS.Palette.textPrimary)
            return Text("\(free) free", comment: "Storage chip: \"12 GB free\"").foregroundStyle(DS.Palette.textSecondary)
        case .alarm where storage.isLow:
            let free = Text(storage.freeFormatted).fontWeight(.bold).foregroundStyle(alarmRed)
            return Text("\(free) left", comment: "Storage chip: \"1.2 GB left\"").foregroundStyle(DS.Palette.textSecondary)
        case .alarm:
            let used = Text(storage.usedFormatted).foregroundStyle(DS.Palette.textPrimary)
            let percent = Text(storage.usedPercent).fontWeight(.bold).foregroundStyle(alarmRed)
            return Text("\(used) used · \(percent)", comment: "Storage chip: \"110 GB used · 92%\"").foregroundStyle(DS.Palette.textSecondary)
        }
    }

    var accessibilityText: String {
        switch mode {
        case .free: String(localized: "\(storage.freeFormatted) available")
        case .alarm where storage.isLow: String(localized: "Only \(storage.freeFormatted) left")
        case .alarm: String(localized: "\(storage.usedFormatted) used, \(storage.usedPercent) of storage")
        }
    }
}
