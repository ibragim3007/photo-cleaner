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

/// Compact glass capsule: usage ring + free or used space.
struct StorageChip: View {
    enum Mode {
        /// Blue ring, «… свободно» (Home).
        case free
        /// Onboarding: always alarming. Low space → «Осталось …», otherwise «… занято · 83%».
        case alarm
    }

    let storage: DeviceStorage
    var mode: Mode = .free

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulses = false

    private var isAlarm: Bool { mode == .alarm }
    private var isLow: Bool { isAlarm && storage.isLow }
    private var alarmRed: Color { DS.Palette.Tint.delete }

    var body: some View {
        StorageReadout(storage: storage, mode: mode, pulses: pulses)
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .glassEffect(isAlarm ? .regular.tint(alarmRed.opacity(isLow ? 0.28 : 0.14)) : .regular, in: .capsule)
            .overlay {
                if isAlarm {
                    Capsule()
                        .strokeBorder(alarmRed.opacity(pulses ? (isLow ? 0.75 : 0.45) : 0.18), lineWidth: 1)
                }
            }
            .shadow(color: isAlarm ? alarmRed.opacity(pulses ? (isLow ? 0.55 : 0.35) : 0.08) : .clear, radius: pulses ? 14 : 6)
            .onAppear {
                guard isAlarm, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: isLow ? 0.7 : 1.4).repeatForever(autoreverses: true)) { pulses = true }
            }
    }
}

/// The chip's content without its capsule: usage ring + text.
/// Home puts it into its own glass pill next to the settings gear.
struct StorageReadout: View {
    let storage: DeviceStorage
    var mode: StorageChip.Mode = .free
    /// Alarm glow phase, driven by `StorageChip`.
    var pulses = false

    private var isAlarm: Bool { mode == .alarm }
    private var ringColors: [Color] { isAlarm ? DS.Swatch.delete.colors : DS.Swatch.ocean.colors }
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
                .stroke(DS.Palette.textTertiary.opacity(0.35), lineWidth: 3)
            Circle()
                .trim(from: 0, to: storage.usedFraction)
                .stroke(
                    AngularGradient(colors: ringColors, center: .center),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: isAlarm ? alarmRed.opacity(pulses ? 0.9 : 0.3) : .clear, radius: pulses ? 4 : 1)
        }
        .frame(width: 16, height: 16)
    }

    private var text: Text {
        switch mode {
        case .free:
            return Text(storage.freeFormatted).foregroundStyle(DS.Palette.textPrimary)
                // Neutral white, not the cool gray: reads clearly on the glass over Home's gradient.
                + Text(" свободно").foregroundStyle(DS.Palette.textPrimary.opacity(0.78))
        case .alarm where storage.isLow:
            return Text("Осталось ").foregroundStyle(DS.Palette.textSecondary)
                + Text(storage.freeFormatted).fontWeight(.bold).foregroundStyle(alarmRed)
        case .alarm:
            return Text(storage.usedFormatted).foregroundStyle(DS.Palette.textPrimary)
                + Text(" занято · ").foregroundStyle(DS.Palette.textSecondary)
                + Text(storage.usedPercent).fontWeight(.bold).foregroundStyle(alarmRed)
        }
    }

    var accessibilityText: String {
        switch mode {
        case .free: "Свободно \(storage.freeFormatted)"
        case .alarm where storage.isLow: "Осталось всего \(storage.freeFormatted)"
        case .alarm: "Занято \(storage.usedFormatted), \(storage.usedPercent) памяти"
        }
    }
}
