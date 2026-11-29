import CoreHaptics
import UIKit

/// The app's tactile language: custom Core Haptics patterns, one per meaning.
/// Use `DSHaptics.shared.play(.keep)` instead of ad-hoc feedback generators.
@MainActor
final class DSHaptics {
    enum Pattern {
        /// Finger picks up a card.
        case grab
        /// Drag crossed the commit threshold.
        case arm
        /// Drag went back below the threshold.
        case disarm
        /// Card thrown to trash: firm thud with a short decaying rumble.
        case delete
        /// Card kept: soft "heartbeat" double tap.
        case keep
        /// Undo: quick rising "rewind" ticks.
        case undo
        /// Saved to an album: bright rising sparkle.
        case save
        /// Cards dealt onto the table.
        case deal
        /// Generic light confirmation.
        case tap
    }

    static let shared = DSHaptics()

    private var engine: CHHapticEngine?

    private init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = true
            engine.resetHandler = { [weak engine] in try? engine?.start() }
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    func play(_ pattern: Pattern) {
        guard let engine else { return }
        do {
            let hapticPattern = try CHHapticPattern(events: events(for: pattern), parameterCurves: curves(for: pattern))
            try engine.start()
            try engine.makePlayer(with: hapticPattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            // Haptics are decoration — never fail loudly.
        }
    }

    // MARK: Patterns

    private func events(for pattern: Pattern) -> [CHHapticEvent] {
        switch pattern {
        case .grab:
            [tap(at: 0, intensity: 0.35, sharpness: 0.9)]
        case .arm:
            [tap(at: 0, intensity: 0.75, sharpness: 0.8)]
        case .disarm:
            [tap(at: 0, intensity: 0.3, sharpness: 0.4)]
        case .delete:
            [
                tap(at: 0, intensity: 1, sharpness: 0.85),
                rumble(at: 0.015, duration: 0.22, intensity: 0.7, sharpness: 0.15),
            ]
        case .keep:
            [
                tap(at: 0, intensity: 0.85, sharpness: 0.35),
                tap(at: 0.14, intensity: 0.55, sharpness: 0.25),
            ]
        case .undo:
            [
                tap(at: 0, intensity: 0.35, sharpness: 0.9),
                tap(at: 0.06, intensity: 0.5, sharpness: 0.9),
                tap(at: 0.12, intensity: 0.7, sharpness: 0.9),
            ]
        case .save:
            [
                tap(at: 0, intensity: 0.45, sharpness: 1),
                tap(at: 0.06, intensity: 0.6, sharpness: 1),
                tap(at: 0.12, intensity: 0.8, sharpness: 1),
                rumble(at: 0.14, duration: 0.14, intensity: 0.35, sharpness: 0.9),
            ]
        case .deal:
            [
                tap(at: 0.05, intensity: 0.3, sharpness: 0.6),
                tap(at: 0.13, intensity: 0.4, sharpness: 0.6),
                tap(at: 0.21, intensity: 0.55, sharpness: 0.6),
            ]
        case .tap:
            [tap(at: 0, intensity: 0.5, sharpness: 0.6)]
        }
    }

    private func curves(for pattern: Pattern) -> [CHHapticParameterCurve] {
        guard pattern == .delete else { return [] }
        return [
            CHHapticParameterCurve(
                parameterID: .hapticIntensityControl,
                controlPoints: [
                    .init(relativeTime: 0, value: 1),
                    .init(relativeTime: 0.22, value: 0),
                ],
                relativeTime: 0.015
            ),
        ]
    }

    private func tap(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time
        )
    }

    private func rumble(at time: TimeInterval, duration: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time,
            duration: duration
        )
    }
}
