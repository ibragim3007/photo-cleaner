import SwiftUI

/// The moment between the look-through and the report: one big number.
///
/// «Можно освободить» — then the gigabytes run up from zero, slow down and land with a thud,
/// and right under them the same space in new photos.
/// Everything is driven by one clock, so the number and the haptics stay in step.
/// A tap jumps to the end; Reduce Motion and VoiceOver open it settled.
struct OnboardingSavingsReveal: View {
    let bytes: Int64
    let photos: Int
    /// Share of the library, e.g. «18 %».
    let share: String
    let onContinue: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var start: Date?
    /// The reveal is over: the clock stops.
    @State private var isSettled = false
    @State private var haptics: DSHaptics.Playback?

    var body: some View {
        TimelineView(.animation(paused: isSettled)) { timeline in
            let t = isSettled ? Script.end : elapsed(at: timeline.date)
            VStack(spacing: 0) {
                Spacer(minLength: DS.Spacing.l)
                stage(at: t)
                Spacer(minLength: DS.Spacing.l)
                OnboardingFooter(title: String(localized: "See What's Taking Up Space"), action: onContinue)
                    .opacity(Self.fade(t, from: Script.footer, over: 0.45))
                    .offset(y: 16 * (1 - Self.fade(t, from: Script.footer, over: 0.45)))
                    .allowsHitTesting(t >= Script.footer)
            }
            .onChange(of: t >= Script.end) { _, isDone in
                if isDone { isSettled = true }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: skip)
        .onAppear(perform: begin)
        .onDisappear { haptics?.stop() }
    }

    // MARK: Stage

    private func stage(at t: Double) -> some View {
        let counted = Self.countProgress(t)
        let landed = t - Script.landing

        return VStack(spacing: DS.Spacing.l) {
            Text("You can free up")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .multilineTextAlignment(.center)
                .opacity(Self.fade(t, from: 0, over: 0.5))
                .offset(y: 14 * (1 - Self.fade(t, from: 0, over: 0.5)))
                .accessibilityAddTraits(.isHeader)

            amount(progress: counted, landed: landed)
                .opacity(Self.fade(t, from: Script.countStart, over: 0.2))
                .frame(height: 170)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("About \(DS.Format.bytes(bytes))")

            equivalent(at: t)
        }
        .padding(.horizontal, DS.Spacing.screen)
    }

    /// The gigabytes, counting up in their final unit so it never flips from МБ to ГБ midway.
    private func amount(progress: Double, landed: Double) -> some View {
        let unit = Self.unit(for: bytes)
        let punch = landed > 0 ? 0.07 * exp(-7 * landed) * sin(min(landed, 1) * .pi * 5) : 0
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Self.number(unit.value * progress, digits: unit.digits))
                .font(.system(size: 104, weight: .heavy, design: .rounded))
                .tracking(-4)
                .contentTransition(.identity)
            Text(unit.label)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .tracking(-0.8)
        }
        .monospacedDigit()
        .foregroundStyle(DS.Palette.accentInk)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .scaleEffect(0.82 + 0.18 * progress + punch)
    }

    /// The same space, as new photos — the number counts up too, a beat after the gigabytes.
    private func equivalent(at t: Double) -> some View {
        let shown = Self.fade(t, from: Script.photos, over: 0.5)
        let counted = Self.easeOut(min(1, max(0, (t - Script.photos) / Script.photosCount)))
        let value = Self.roundedCount(Double(photos) * counted, final: photos)

        return VStack(spacing: DS.Spacing.xs) {
            HStack(spacing: DS.Spacing.s) {
                Capsule().fill(DS.Palette.stroke).frame(width: 28, height: 1.5)
                Text("that's room for")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                Capsule().fill(DS.Palette.stroke).frame(width: 28, height: 1.5)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value.formatted(.number.locale(DS.Format.locale)))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .tracking(-1.2)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(DS.Format.unitWord(String(localized: "onboarding.newPhotosWord", defaultValue: "\(photos) new photos", comment: "Shown after a big number; the number itself is dropped on screen")))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)

            Text("That's \(share) of your whole library")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.accentInk)
                .padding(.horizontal, DS.Spacing.s)
                .padding(.vertical, 5)
                .background(Capsule().fill(DS.Palette.accentSoft))
                .padding(.top, DS.Spacing.xs)
                .opacity(Self.fade(t, from: Script.photos + 0.35, over: 0.4))
        }
        .opacity(shown)
        .offset(y: 18 * (1 - shown))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("That's room for \(photos) new photos. That's \(share) of your whole library")
    }

    // MARK: Clock

    /// Beats of the reveal, in seconds from its start.
    private enum Script {
        static let countStart = 0.45
        static let countDuration = 2.1
        static var landing: Double { countStart + countDuration }
        static var photos: Double { landing + 0.3 }
        static let photosCount = 0.8
        static var footer: Double { photos + 0.75 }
        static var end: Double { max(footer + 0.5, landing + 1.4) }
    }

    private func elapsed(at date: Date) -> Double {
        guard let start else { return 0 }
        return max(0, date.timeIntervalSince(start))
    }

    private func begin() {
        guard start == nil else { return }
        if reduceMotion || voiceOver {
            start = .now.addingTimeInterval(-Script.end)
            isSettled = true
            return
        }
        start = .now
        haptics = DSHaptics.shared.play(script: Self.hapticScript)
    }

    /// A tap runs straight to the settled screen.
    private func skip() {
        guard let start, Date.now.timeIntervalSince(start) < Script.footer else { return }
        haptics?.stop()
        haptics = nil
        self.start = .now.addingTimeInterval(-Script.end)
        isSettled = true
        DSHaptics.shared.play(.keep)
    }

    // MARK: Haptics

    /// Ticks that slow down with the number, a thud as it lands, a light patter with the photos.
    private static let hapticScript: [DSHaptics.Beat] = {
        var beats: [DSHaptics.Beat] = []
        let ticks = 16
        for i in 1..<ticks {
            let p = Double(i) / Double(ticks)
            let time = Script.countStart + Script.countDuration * inverseCount(p)
            beats.append(.tap(at: time, intensity: Float(0.22 + 0.3 * p), sharpness: 0.85))
        }
        beats.append(.tap(at: Script.landing, intensity: 1, sharpness: 0.45))
        beats.append(.buzz(at: Script.landing + 0.02, duration: 0.28, intensity: 0.55, sharpness: 0.15))
        for i in 0..<4 {
            beats.append(.tap(at: Script.photos + 0.08 + Double(i) * 0.12, intensity: 0.3, sharpness: 0.9))
        }
        return beats
    }()

    // MARK: Curves

    /// How far the gigabytes have counted: a quick start and a long, slowing finish.
    private static func countProgress(_ t: Double) -> Double {
        let x = min(1, max(0, (t - Script.countStart) / Script.countDuration))
        return 1 - pow(1 - x, 4)
    }

    /// When the count reaches `p`, as a share of its duration.
    private static func inverseCount(_ p: Double) -> Double {
        1 - pow(1 - p, 0.25)
    }

    private static func easeOut(_ x: Double) -> Double {
        1 - pow(1 - x, 3)
    }

    /// 0 before `from`, eased to 1 over `duration`.
    private static func fade(_ t: Double, from: Double, over duration: Double) -> Double {
        let x = min(1, max(0, (t - from) / duration))
        return x * x * (3 - 2 * x)
    }

    // MARK: Numbers

    private struct Unit {
        let value: Double
        let label: String
        let digits: Int
    }

    /// The final amount in the unit and precision `DS.Format.bytes` would show it in.
    private static func unit(for bytes: Int64) -> Unit {
        let value = Double(max(0, bytes))
        if value >= 1_000_000_000 {
            let gb = value / 1_000_000_000
            return Unit(value: gb, label: String(localized: "GB", comment: "Gigabytes unit"), digits: gb < 10 ? 1 : 0)
        }
        let mb = value / 1_000_000
        return Unit(value: mb, label: String(localized: "MB", comment: "Megabytes unit"), digits: mb < 10 ? 1 : 0)
    }

    private static func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(DS.Format.locale))
    }

    /// Counts in the same steps the final number is rounded to, so 2 600 doesn't pass through 2 613.
    private static func roundedCount(_ value: Double, final: Int) -> Int {
        let step = final >= 1_000 ? 10 : 1
        return value >= Double(final) ? final : Int(value) / step * step
    }
}

#Preview("Savings") {
    OnboardingSavingsReveal(bytes: 9_400_000_000, photos: 2_600, share: "19 %") {}
        .background(OnboardingBackground())
}
