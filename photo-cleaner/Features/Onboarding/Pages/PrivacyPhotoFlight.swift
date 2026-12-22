import SwiftUI
import UIKit

/// A photo that tries to leave the iPhone: it jumps out of the drawn gallery, flies to the edge
/// of the real screen, squashes against it and comes back to its place.
///
/// The whole flight is a function of time, so the picture and the haptic track (`beats`),
/// started together, stay in step. All points are in the drawn phone's own coordinates.
struct PrivacyPhotoFlight: Identifiable {
    /// Where a flight bumps: a side of the screen and how far along it (0…1, from the top or left).
    struct Target {
        let edge: Edge
        let along: CGFloat
    }

    struct Hit {
        let edge: Edge
        /// The spot on the screen's edge.
        let contact: CGPoint
        /// The photo's center as it touches the edge.
        let center: CGPoint
        let angle: Double
        /// When it touches, from the start of the flight.
        let time: TimeInterval
    }

    struct Pose {
        var center: CGPoint
        var angle: Double = 0
        /// 0 — the size it has in the gallery, 1 — full size in the air.
        var growth: CGFloat = 1
        var squash = CGSize(width: 1, height: 1)
    }

    /// The photo's side while it flies.
    static let side: CGFloat = 62
    static let flash: TimeInterval = 0.5
    private static let lift: TimeInterval = 0.2
    /// How long the photo stays pressed against the edge.
    private static let press: TimeInterval = 0.11

    let id = UUID()
    let tile: Int
    let start: Date
    let hits: [Hit]
    let duration: TimeInterval

    private let home: CGPoint
    /// Flying time to each hit, then back home.
    private let legs: [TimeInterval]

    /// `screen` is the real screen in the drawn phone's coordinates.
    init(tile: Int, home: CGPoint, targets: [Target], screen: CGRect, start: Date) {
        var clock = Self.lift
        var from = home
        var legs: [TimeInterval] = []
        var hits: [Hit] = []
        for (index, target) in targets.enumerated() {
            let angle: Double = index.isMultiple(of: 2) ? 13 : -10
            let radians = angle * .pi / 180
            // Half of the tilted photo's bounding box: it touches the edge with its corner.
            let reach = Self.side / 2 * CGFloat(abs(cos(radians)) + abs(sin(radians)))
            let contact = switch target.edge {
            case .leading: CGPoint(x: screen.minX, y: screen.minY + screen.height * target.along)
            case .trailing: CGPoint(x: screen.maxX, y: screen.minY + screen.height * target.along)
            case .top: CGPoint(x: screen.minX + screen.width * target.along, y: screen.minY)
            case .bottom: CGPoint(x: screen.minX + screen.width * target.along, y: screen.maxY)
            }
            let normal = target.edge.outward
            let center = CGPoint(x: contact.x - normal.dx * reach, y: contact.y - normal.dy * reach)
            let leg = max(0.28, from.distance(to: center) / 1000)
            clock += leg
            legs.append(leg)
            hits.append(Hit(edge: target.edge, contact: contact, center: center, angle: angle, time: clock))
            clock += Self.press
            from = center
        }
        let back = max(0.5, from.distance(to: home) / 620)
        legs.append(back)

        self.tile = tile
        self.home = home
        self.start = start
        self.hits = hits
        self.legs = legs
        duration = clock + back
    }

    // MARK: Motion

    func pose(at time: TimeInterval) -> Pose {
        guard time > 0, let first = hits.first else { return Pose(center: home, growth: 0) }
        if time < Self.lift {
            // Leans back a little before it jumps.
            let u = CGFloat(time / Self.lift)
            let length = max(1, home.distance(to: first.center))
            let lean = 5 * sin(.pi * u) / length
            return Pose(
                center: CGPoint(x: home.x - (first.center.x - home.x) * lean, y: home.y - (first.center.y - home.y) * lean),
                growth: 1 - pow(1 - u, 2)
            )
        }

        var t = time - Self.lift
        for (index, leg) in legs.enumerated() {
            let isLast = index == hits.count
            let from = index == 0 ? home : hits[index - 1].center
            let to = isLast ? home : hits[index].center
            if t < leg {
                let u = CGFloat(t / leg)
                // Picks up speed on the way out, brakes on the way home, never slows before a hit.
                let e = index == 0 ? pow(u, 1.5) : isLast ? 1 - pow(1 - u, 2.2) : u
                let startAngle = index == 0 ? 0 : hits[index - 1].angle
                let endAngle = isLast ? 0 : hits[index].angle
                // A slight arc, so the way back isn't the way out. Straight from edge to edge:
                // there an arc could cross the screen's side before the hit.
                let bow = index == 0 || isLast ? 0.09 * sin(.pi * e) : 0
                return Pose(
                    center: CGPoint(
                        x: from.x + (to.x - from.x) * e - (to.y - from.y) * bow,
                        y: from.y + (to.y - from.y) * e + (to.x - from.x) * bow
                    ),
                    angle: startAngle + (endAngle - startAngle) * Double(e),
                    growth: isLast ? 1 - Self.smooth((u - 0.35) / 0.65) : 1
                )
            }
            t -= leg

            guard !isLast else { break }
            if t < Self.press {
                let hit = hits[index]
                let force = sin(.pi * CGFloat(t / Self.press))
                let normal = hit.edge.outward
                let across = 1 - 0.4 * force
                let along = 1 + 0.2 * force
                // Stays glued to the edge while it's flattened.
                let reach = abs(hit.contact.x - hit.center.x) * abs(normal.dx) + abs(hit.contact.y - hit.center.y) * abs(normal.dy)
                let push = reach * (1 - across)
                return Pose(
                    center: CGPoint(x: hit.center.x + normal.dx * push, y: hit.center.y + normal.dy * push),
                    angle: hit.angle,
                    squash: normal.dx != 0 ? CGSize(width: across, height: along) : CGSize(width: along, height: across)
                )
            }
            t -= Self.press
        }
        return Pose(center: home, growth: 0)
    }

    private static func smooth(_ x: CGFloat) -> CGFloat {
        let x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }

    // MARK: Haptics

    /// A knock on glass at every hit — a hard tap, its echo and a short rattle —
    /// and a faint tick as the photo drops back into its place.
    var beats: [DSHaptics.Beat] {
        let knocks = hits.enumerated().flatMap { index, hit -> [DSHaptics.Beat] in
            let strength: Float = index == 0 ? 1 : 0.8
            return [
                .tap(at: hit.time, intensity: strength, sharpness: 0.75),
                .buzz(at: hit.time + 0.012, duration: 0.09, intensity: 0.5 * strength, sharpness: 0.2),
                .tap(at: hit.time + 0.1, intensity: 0.4 * strength, sharpness: 0.4),
            ]
        }
        return knocks + [.tap(at: duration - 0.06, intensity: 0.28, sharpness: 0.5)]
    }

    // MARK: Repertoire

    /// The flights in the order they're shown, over and over. The top is hit away from the
    /// Dynamic Island, the sides away from the rounded corners.
    static let program: [(tile: Int, targets: [Target])] = [
        (3, [Target(edge: .leading, along: 0.5)]),
        (8, [Target(edge: .trailing, along: 0.62)]),
        (1, [Target(edge: .top, along: 0.8), Target(edge: .trailing, along: 0.3)]),
        (12, [Target(edge: .bottom, along: 0.24), Target(edge: .leading, along: 0.74)]),
        (5, [Target(edge: .trailing, along: 0.44)]),
        (0, [Target(edge: .top, along: 0.18), Target(edge: .leading, along: 0.36)]),
        (13, [Target(edge: .bottom, along: 0.72)]),
    ]

    /// The window the app fills: its sides are the edges of the iPhone's screen.
    @MainActor
    static var screenBounds: CGRect? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow?.bounds
    }
}

// MARK: - Layer

/// Draws the photos in the air and the flash each one leaves on the edge it hits.
/// Laid over the drawn phone; reaches past it, up to the edges of the screen.
struct PrivacyFlightLayer<Photo: View>: View {
    let flights: [PrivacyPhotoFlight]
    /// The photo's side in the gallery.
    let restSide: CGFloat
    /// The picture of a tile, at the given side.
    @ViewBuilder let photo: (Int, CGFloat) -> Photo

    var body: some View {
        TimelineView(.animation(paused: flights.isEmpty)) { context in
            ZStack {
                ForEach(flights) { flight in
                    let time = context.date.timeIntervalSince(flight.start)
                    ForEach(Array(flight.hits.enumerated()), id: \.offset) { _, hit in
                        flash(hit, age: time - hit.time)
                    }
                    card(flight, pose: flight.pose(at: time))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func card(_ flight: PrivacyPhotoFlight, pose: PrivacyPhotoFlight.Pose) -> some View {
        let side = PrivacyPhotoFlight.side
        let rest = restSide / side
        let shape = RoundedRectangle(cornerRadius: side * 0.2, style: .continuous)
        // Drawn at full size and scaled down, so it's crisp in the air.
        return photo(flight.tile, side)
            .background(shape.fill(DS.Palette.surface))
            .overlay(shape.strokeBorder(DS.Palette.textPrimary, lineWidth: 2.5).opacity(Double(pose.growth)))
            .scaleEffect(rest + (1 - rest) * pose.growth)
            .rotationEffect(.degrees(pose.angle))
            .scaleEffect(x: pose.squash.width, y: pose.squash.height)
            .position(pose.center)
    }

    /// The edge lights up where it was hit: a bar that runs along it and fades.
    @ViewBuilder
    private func flash(_ hit: PrivacyPhotoFlight.Hit, age: TimeInterval) -> some View {
        if age >= 0, age < PrivacyPhotoFlight.flash {
            let u = CGFloat(age / PrivacyPhotoFlight.flash)
            let length = 50 + 150 * (1 - pow(1 - u, 3))
            let thickness = 12 * (1 - u) + 2
            let isSide = hit.edge.outward.dx != 0
            Capsule()
                .fill(DS.Palette.accent)
                .frame(width: isSide ? thickness : length, height: isSide ? length : thickness)
                .opacity(Double(1 - u))
                .position(hit.contact)
        }
    }
}

// MARK: - Helpers

private extension Edge {
    /// Points off the screen.
    var outward: CGVector {
        switch self {
        case .leading: CGVector(dx: -1, dy: 0)
        case .trailing: CGVector(dx: 1, dy: 0)
        case .top: CGVector(dx: 0, dy: -1)
        case .bottom: CGVector(dx: 0, dy: 1)
        }
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }
}
