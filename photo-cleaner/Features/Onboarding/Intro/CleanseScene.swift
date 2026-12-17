import SwiftUI
import UIKit

// The launch intro: a glass "storage" box crammed with photos. A beam of light sweeps it,
// the junk crumbles into glittering dust, and the keepers drop into neat rows that fill
// only half of the box — the other half is free space.
//
// Every frame is a pure function of the script time `t`, so the intro can be fast-forwarded
// (a tap) or shown straight at its end (Reduce Motion) with nothing to unwind.

// MARK: - Script

/// When each act happens, in seconds from the start.
enum CleanseScript {
    /// The empty box fades in.
    static let boxIn = 0.0
    /// Photos rain into the box, faster and faster.
    static let fillStart = 0.25
    static let fillEnd = 1.15
    /// Full: a shudder and a red pulse, then the beam.
    static let sweepStart = 1.45
    static let sweepEnd = 2.75
    /// The keepers drop into rows.
    static let settleStart = 2.55
    static let settleEnd = 3.4
    /// The welcome screen takes over.
    static let end = 3.65
    /// The free half counts up the photos it has room for: starts as the rows land and runs on
    /// (on its own clock) while the box glides into its slot.
    static let countStart = settleStart + 0.55
    static let countDuration = 1.35
    static let freedPhotos = 1000

    /// When the count passes `fraction` of `freedPhotos`; it eases out like a cubic.
    static func countTime(at fraction: Double) -> Double {
        countStart + (1 - cbrt(1 - min(1, max(0, fraction)))) * countDuration
    }

    /// Top and bottom of the beam's path, in box coordinates.
    static let frontStart: CGFloat = -78
    static let frontEnd: CGFloat = CleanseGeometry.height + 50
    /// Depth of the burning zone behind the beam.
    static let band: CGFloat = 34

    /// The beam's y (box coordinates) at time `t`: sine ease in and out.
    static func front(at t: Double) -> CGFloat {
        let p = min(1, max(0, (t - sweepStart) / (sweepEnd - sweepStart)))
        let eased = 0.5 - 0.5 * cos(.pi * p)
        return frontStart + (frontEnd - frontStart) * eased
    }

    /// When the beam reaches `y` (box coordinates) — the inverse of `front(at:)`.
    static func time(atFront y: CGFloat) -> Double {
        let eased = min(1, max(0, Double((y - frontStart) / (frontEnd - frontStart))))
        let p = acos(1 - 2 * eased) / .pi
        return sweepStart + p * (sweepEnd - sweepStart)
    }

    /// 0…1: how far the photos have filled the box (continuous, follows the landing curve).
    static func fillProgress(at t: Double) -> Double {
        let p = min(1, max(0, (t - fillStart) / (fillEnd - fillStart)))
        return 1 - pow(1 - p, 1 / CleanseScene.landingCurve)
    }

    /// 0…1 used space shown by the label's ring.
    static func level(at t: Double) -> Double {
        let filled = 0.06 + 0.92 * fillProgress(at: t)
        let cleaned = CleanseMath.smoothstep(sweepStart + 0.1, sweepEnd + 0.1, t)
        return filled - 0.49 * cleaned
    }

    /// 0…1: the red "full" alarm on the box.
    static func alarm(at t: Double) -> Double {
        let full = CleanseMath.smoothstep(0.45, 1, fillProgress(at: t))
        let fading = 1 - CleanseMath.smoothstep(sweepStart, sweepStart + (sweepEnd - sweepStart) * 0.7, t)
        return full * fading
    }

    /// 0…1: the calm blue glow once the box is clean.
    static func calm(at t: Double) -> Double {
        CleanseMath.smoothstep(sweepStart + 0.4, settleEnd, t)
    }

    /// 0…1: the box straightens up from its tilted, messy pose as it's cleaned.
    static func tilt(at t: Double) -> Double {
        1 - CleanseMath.smoothstep(sweepStart - 0.1, settleEnd + 0.1, t)
    }

    /// Horizontal shudder when the box is full.
    static func shake(at t: Double) -> CGFloat {
        let s = t - fillEnd
        guard s > 0, s < 0.6 else { return 0 }
        return CGFloat(sin(s * 2 * .pi * 11) * 5 * exp(-s * 7))
    }

    /// 0…1: the empty half lights up (free slots, glow, sparkles).
    static func freeSpace(at t: Double) -> Double {
        CleanseMath.smoothstep(settleStart + 0.25, settleEnd + 0.15, t)
    }
}

// MARK: - Geometry

/// The box: a 6 × 8 grid of photo slots. All scene coordinates are in its space (top-left origin).
enum CleanseGeometry {
    static let columns = 6
    static let rows = 8
    /// The settled keepers fill the bottom rows from here down.
    static let firstKeptRow = 4
    static let width: CGFloat = 336
    static let padding: CGFloat = 10
    static let gap: CGFloat = 5
    static let tile: CGFloat = (width - padding * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)
    static let height: CGFloat = padding * 2 + tile * CGFloat(rows) + gap * CGFloat(rows - 1)
    static let size = CGSize(width: width, height: height)
    static let corner: CGFloat = 32
    static let tileCorner: CGFloat = 11
    /// The top rows the cleanup frees, in box coordinates.
    static let freeRect = CGRect(
        x: 0, y: padding,
        width: width, height: tile * CGFloat(firstKeptRow) + gap * CGFloat(firstKeptRow - 1)
    )

    /// Room around the box for the overflowing pile, the label and the rising dust.
    static let stage = EdgeInsets(top: 190, leading: 90, bottom: 60, trailing: 90)
    static let stageSize = CGSize(
        width: width + stage.leading + stage.trailing,
        height: height + stage.top + stage.bottom
    )

    static func center(column: Int, row: Int) -> CGPoint {
        CGPoint(
            x: padding + tile / 2 + CGFloat(column) * (tile + gap),
            y: padding + tile / 2 + CGFloat(row) * (tile + gap)
        )
    }
}

// MARK: - Photos

/// The bundled sample photos the box is filled with: 43 different shots (Unsplash, via Lorem Picsum),
/// 216 px JPEG squares, ~8 KB each. Every tile shows its own photo.
/// JPEG on purpose: for HEIC the asset catalog also stores a ~48 KB uncompressed fallback per image.
nonisolated enum CleansePhotos {
    /// `intro-01` … `intro-43`.
    static let all = (1...43).map { String(format: "intro-%02d", $0) }
    /// The first ones are the bright, sharp keepers; the rest end up blurred or dark in the junk.
    static let keeperCount = 24
    static var junkRange: Range<Int> { keeperCount..<all.count }
}

/// Small decoded copies of the sample photos, plus what the dust needs: their colors.
nonisolated struct CleanseAssets: @unchecked Sendable {
    /// Indexed like `CleansePhotos.all`.
    let photos: [UIImage]
    /// Blurred copies (the junk photos only; the keepers keep their originals here).
    let blurred: [UIImage]
    /// A coarse color grid per photo (`gridSize` × `gridSize`, row by row), for the dust.
    let colors: [[SIMD3<Double>]]

    static let gridSize = 4

    /// Decodes the photos (already tiny) and blurs the junk ones. Run it off the main thread.
    static func load() -> CleanseAssets {
        let photos = CleansePhotos.all.map { name -> UIImage in
            guard let image = UIImage(named: name) else { return UIImage() }
            // Decode now, not on the first frame that draws it.
            return image.preparingForDisplay() ?? image
        }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        let blurred = photos.indices.map { index in
            CleansePhotos.junkRange.contains(index) ? blur(photos[index], context: context) : photos[index]
        }
        return CleanseAssets(photos: photos, blurred: blurred, colors: photos.map(colorGrid))
    }

    private static func blur(_ image: UIImage, context: CIContext) -> UIImage {
        guard let input = CIImage(image: image) else { return image }
        let output = input.clampedToExtent()
            .applyingGaussianBlur(sigma: 6)
            .cropped(to: input.extent)
        guard let cgImage = context.createCGImage(output, from: input.extent) else { return image }
        return UIImage(cgImage: cgImage)
    }

    private static func colorGrid(_ image: UIImage) -> [SIMD3<Double>] {
        let n = gridSize
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        let fallback = [SIMD3<Double>](repeating: SIMD3(0.6, 0.65, 0.8), count: n * n)
        guard let cgImage = image.cgImage else { return fallback }
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return fallback }
        return (0..<(n * n)).map { i in
            SIMD3(Double(pixels[i * 4]), Double(pixels[i * 4 + 1]), Double(pixels[i * 4 + 2])) / 255
        }
    }

    /// The photo's color at a unit point (0…1, top-left origin).
    func color(photo: Int, at point: CGPoint) -> SIMD3<Double> {
        let grid = colors[photo]
        let n = Self.gridSize
        let x = min(n - 1, max(0, Int(point.x * CGFloat(n))))
        let y = min(n - 1, max(0, Int(point.y * CGFloat(n))))
        // The bitmap's first row is the top of the image.
        return grid[y * n + x]
    }
}

// MARK: - Tiles

struct CleanseTile {
    enum Look {
        /// A sharp photo (`CleansePhotos.all` index).
        case photo(Int)
        /// A blurred junk photo.
        case blurred(Int)
        /// An underexposed photo.
        case dark(Int)
        /// A fake app screenshot; the value picks its look (`CleanseScreenshot`).
        case screenshot(Int)
    }

    struct Pose {
        var center: CGPoint
        var rotation: Double
        var scale: CGFloat
        var opacity: Double
        /// 0…1 white flash as the beam blesses a keeper.
        var flash: Double
    }

    let look: Look
    let isJunk: Bool
    /// Crop: zoom ≥ 1 and where the window sits (0…1).
    let zoom: CGFloat
    let anchor: UnitPoint

    /// The messy pile.
    let chaosCenter: CGPoint
    let chaosRotation: Double
    let chaosScale: CGFloat
    /// Extra spin while it falls in.
    let dropSpin: Double
    let landTime: Double

    /// Keepers: the beam passes its center and it straightens up.
    let passTime: Double
    /// Keepers: its slot in the settled rows, and when it starts moving there.
    let target: CGPoint?
    let settleDelay: Double

    static let dropDuration = 0.32

    func pose(at t: Double) -> Pose? {
        let dropStart = landTime - Self.dropDuration
        guard t >= dropStart else { return nil }

        // Falls in from above the camera: big and a little spun, lands with a soft squash.
        let drop = CleanseMath.spring(t - dropStart, response: 0.42, damping: 0.64)
        var pose = Pose(
            center: CGPoint(x: chaosCenter.x, y: chaosCenter.y - 30 * CGFloat(1 - drop)),
            rotation: chaosRotation + dropSpin * (1 - drop),
            scale: chaosScale * CGFloat(1.5 - 0.5 * drop),
            opacity: min(1, (t - dropStart) / 0.1),
            flash: 0
        )
        guard !isJunk else { return pose }

        // The beam passes: a flash, and the photo squares up.
        let blessed = t - passTime
        if blessed > 0 {
            let straight = CleanseMath.spring(blessed, response: 0.5, damping: 0.68)
            pose.rotation *= 1 - straight
            pose.scale += (1 - pose.scale) * CGFloat(straight)
            pose.flash = exp(-blessed * 5.5)
        }

        // Then it drops into its row, lifting a touch on the way.
        if let target {
            let move = CleanseMath.spring(t - CleanseScript.settleStart - settleDelay, response: 0.56, damping: 0.74)
            pose.center = CGPoint(
                x: chaosCenter.x + (target.x - chaosCenter.x) * CGFloat(move),
                y: chaosCenter.y + (target.y - chaosCenter.y) * CGFloat(move)
            )
            pose.scale *= 1 + 0.08 * CGFloat(sin(.pi * min(1, max(0, move))))
        }
        return pose
    }
}

// MARK: - Dust

struct CleanseParticle {
    let origin: CGPoint
    let spawn: Double
    let life: Double
    let velocity: CGVector
    let swirlFrequency: Double
    let swirlPhase: Double
    let swirlAmplitude: CGFloat
    let size: CGFloat
    /// A twinkling star rather than a speck of dust.
    let isSparkle: Bool
    /// Which tile it came from and where on it (unit point), for its color.
    let tile: Int
    let unit: CGPoint
    /// The brand color it cools down to.
    let tint: SIMD3<Double>

    struct State {
        let position: CGPoint
        let size: CGFloat
        let opacity: Double
        /// 0…1 how far it has turned from the photo's color to the brand tint.
        let glow: Double
    }

    func state(at t: Double) -> State? {
        let age = t - spawn
        guard age > 0, age < life else { return nil }
        let k = age / life
        let drag = (1 - exp(-2.4 * age)) / 2.4
        let x = origin.x + velocity.dx * drag + swirlAmplitude * CGFloat(sin(age * swirlFrequency + swirlPhase) * k)
        let y = origin.y + velocity.dy * drag - 34 * CGFloat(age * age)
        let fadeIn = min(1, age / 0.06)
        return State(
            position: CGPoint(x: x, y: y),
            size: size * CGFloat(1 - 0.65 * k),
            opacity: fadeIn * pow(1 - k, 1.4),
            glow: CleanseMath.smoothstep(0.05, 0.55, k)
        )
    }
}

// MARK: - Scene

/// The generated pile: which photos, where, which are junk, where the keepers go, and the dust.
/// Seeded, so it's the same every launch.
struct CleanseScene {
    /// Landing times bunch up toward the end: the box fills faster and faster.
    static let landingCurve = 1.7
    static let shared = CleanseScene()

    let tiles: [CleanseTile]
    let particles: [CleanseParticle]
    /// Indices into `tiles`, in drawing order.
    let junk: [Int]
    let kept: [Int]

    private init() {
        var rng = CleanseRandom(seed: 0xC1EA_5E)
        let g = CleanseGeometry.self
        let s = g.tile

        // 1. The pile: every slot jostled, turned and sized a little differently, plus a few on top.
        struct Draft {
            var center: CGPoint
            var rotation: Double
            var scale: CGFloat
            var row: Int
            var isJunk: Bool
        }
        var drafts: [Draft] = []
        for row in 0..<g.rows {
            // Half of every row is junk, so the beam has something to burn all the way down.
            let junkColumns = Set((0..<g.columns).shuffled(using: &rng).prefix(g.columns / 2))
            for column in 0..<g.columns {
                let slot = g.center(column: column, row: row)
                drafts.append(Draft(
                    center: CGPoint(x: slot.x + s * rng.cgFloat(-0.34...0.34), y: slot.y + s * rng.cgFloat(-0.34...0.34)),
                    rotation: rng.double(-0.26...0.26),
                    scale: rng.cgFloat(0.94...1.14),
                    row: row,
                    isJunk: junkColumns.contains(column)
                ))
            }
        }
        for _ in 0..<5 {
            drafts.append(Draft(
                center: CGPoint(x: rng.cgFloat((g.padding + s * 0.6)...(g.width - g.padding - s * 0.6)), y: -s * rng.cgFloat(0.02...0.42)),
                rotation: rng.double(-0.45...0.45),
                scale: rng.cgFloat(0.96...1.1),
                row: -1,
                isJunk: true
            ))
        }

        // 2. Where the keepers settle: the lowest ones take the bottom row, and so on up.
        let keptDrafts = drafts.indices.filter { !drafts[$0].isJunk }
            .sorted { drafts[$0].center.y > drafts[$1].center.y }
        var targets: [Int: (column: Int, row: Int)] = [:]
        for (rank, chunk) in stride(from: 0, to: keptDrafts.count, by: g.columns).enumerated() {
            let row = g.rows - 1 - rank
            let inRow = keptDrafts[chunk..<min(chunk + g.columns, keptDrafts.count)]
                .sorted { drafts[$0].center.x < drafts[$1].center.x }
            for (column, index) in inRow.enumerated() { targets[index] = (column, row) }
        }

        // 3. Landing order: bottom first, like filling a box, with some shuffle; the overflow lands last.
        var landingKeys: [Double] = []
        for (i, draft) in drafts.enumerated() {
            landingKeys.append(draft.row < 0 ? 100 + Double(i) : Double(g.rows - draft.row) + rng.double(0...2.6))
        }
        let order = drafts.indices.sorted { landingKeys[$0] < landingKeys[$1] }
        var landTimes = [Double](repeating: 0, count: drafts.count)
        for (rank, index) in order.enumerated() {
            let u = Double(rank) / Double(drafts.count - 1)
            let p = 1 - pow(1 - u, Self.landingCurve)
            landTimes[index] = CleanseScript.fillStart + Self.dropDurationLead + (CleanseScript.fillEnd - CleanseScript.fillStart - Self.dropDurationLead) * p
        }

        // 4. Looks: every tile gets a photo of its own. The keepers get the bright, sharp shots;
        //    the junk is app screenshots and the other photos, blurred or underexposed.
        var looks = [CleanseTile.Look?](repeating: nil, count: drafts.count)
        var crops = [(zoom: CGFloat, anchor: UnitPoint)](repeating: (1, .center), count: drafts.count)
        let keeperPhotos = Array(0..<CleansePhotos.keeperCount).shuffled(using: &rng)
        // Sorted: a dictionary's order changes between launches, and the pile must not.
        for index in targets.keys.sorted() {
            guard let slot = targets[index] else { continue }
            let k = (slot.row - g.firstKeptRow) * g.columns + slot.column
            looks[index] = .photo(keeperPhotos[k % keeperPhotos.count])
            crops[index] = (rng.cgFloat(1...1.3), UnitPoint(x: rng.double(0.25...0.75), y: rng.double(0.25...0.75)))
        }
        let junkTiles = drafts.indices.filter { drafts[$0].isJunk }
        var junkPhotos = Array(CleansePhotos.junkRange).shuffled(using: &rng)
        let screenshotCount = junkTiles.count - junkPhotos.count
        var junkKinds = Array(repeating: 0, count: screenshotCount)
            + (0..<junkPhotos.count).map { $0.isMultiple(of: 2) ? 1 : 2 }
        junkKinds.shuffle(using: &rng)
        var screenshots = 0
        for (n, index) in junkTiles.enumerated() {
            crops[index] = (rng.cgFloat(1...1.25), UnitPoint(x: rng.double(0.3...0.7), y: rng.double(0.3...0.7)))
            switch junkKinds[n] {
            case 1 where !junkPhotos.isEmpty:
                looks[index] = .blurred(junkPhotos.removeLast())
            case 2 where !junkPhotos.isEmpty:
                looks[index] = .dark(junkPhotos.removeLast())
            default:
                // Each screenshot a different app: its own layout and accent.
                looks[index] = .screenshot(screenshots)
                screenshots += 1
            }
        }

        // 5. Tiles.
        var tiles: [CleanseTile] = []
        for (i, draft) in drafts.enumerated() {
            var target: CGPoint?
            var settleDelay = 0.0
            if let slot = targets[i] {
                target = g.center(column: slot.column, row: slot.row)
                settleDelay = Double(g.rows - 1 - slot.row) * 0.075 + Double(slot.column) * 0.012 + rng.double(0...0.025)
            }
            tiles.append(CleanseTile(
                look: looks[i] ?? .screenshot(0),
                isJunk: draft.isJunk,
                zoom: crops[i].zoom,
                anchor: crops[i].anchor,
                chaosCenter: draft.center,
                chaosRotation: draft.rotation,
                chaosScale: draft.scale,
                dropSpin: rng.double(-0.5...0.5),
                landTime: landTimes[i],
                passTime: CleanseScript.time(atFront: draft.center.y + CleanseScript.band * 0.3),
                target: target,
                settleDelay: settleDelay
            ))
        }

        // 6. Dust: each junk photo crumbles into specks that rise, swirl and cool to the brand colors.
        let tints: [SIMD3<Double>] = [
            SIMD3(0.25, 0.78, 1.0), SIMD3(0.31, 0.48, 1.0), SIMD3(0.6, 0.39, 1.0), SIMD3(0.55, 0.92, 1.0),
        ]
        var particles: [CleanseParticle] = []
        for (index, tile) in tiles.enumerated() where tile.isJunk {
            for n in 0..<38 {
                let unit = CGPoint(x: rng.double(0...1), y: rng.double(0...1))
                let local = CGPoint(x: (unit.x - 0.5) * s * tile.chaosScale, y: (unit.y - 0.5) * s * tile.chaosScale)
                let cosR = cos(tile.chaosRotation), sinR = sin(tile.chaosRotation)
                let origin = CGPoint(
                    x: tile.chaosCenter.x + local.x * cosR - local.y * sinR,
                    y: tile.chaosCenter.y + local.x * sinR + local.y * cosR
                )
                let isSparkle = n % 8 == 0
                let outward = (origin.x - g.width / 2) * 0.22
                particles.append(CleanseParticle(
                    origin: origin,
                    spawn: CleanseScript.time(atFront: origin.y + CleanseScript.band * 0.62) + rng.double(-0.04...0.07),
                    life: isSparkle ? rng.double(1.2...1.9) : rng.double(0.8...1.6),
                    velocity: CGVector(dx: rng.cgFloat(-46...46) + outward, dy: rng.cgFloat(-150...(-45))),
                    swirlFrequency: rng.double(3...7),
                    swirlPhase: rng.double(0...(2 * .pi)),
                    swirlAmplitude: rng.cgFloat(6...20),
                    size: isSparkle ? rng.cgFloat(6...10) : rng.cgFloat(1.6...3.6),
                    isSparkle: isSparkle,
                    tile: index,
                    unit: unit,
                    tint: isSparkle ? SIMD3(0.85, 0.97, 1.0) : tints[rng.int(0...(tints.count - 1))]
                ))
            }
        }

        self.tiles = tiles
        self.particles = particles
        junk = tiles.indices.filter { tiles[$0].isJunk }
        // Keepers drawn bottom rows last, so the ones dropping in pass over the settled ones.
        kept = tiles.indices.filter { !tiles[$0].isJunk }
            .sorted { (tiles[$0].target?.y ?? 0) < (tiles[$1].target?.y ?? 0) }
    }

    /// The first photo needs its whole fall inside the fill act.
    private static let dropDurationLead = CleanseTile.dropDuration * 0.6

    /// The photo's color for a speck of dust (screenshots are pale UI with an accent).
    func color(of particle: CleanseParticle, assets: CleanseAssets) -> SIMD3<Double> {
        switch tiles[particle.tile].look {
        case .photo(let photo), .blurred(let photo):
            return assets.color(photo: photo, at: particle.unit)
        case .dark(let photo):
            return assets.color(photo: photo, at: particle.unit) * 0.4
        case .screenshot(let variant):
            if particle.unit.y > 0.3, particle.unit.y < 0.7, particle.unit.x > 0.35 { return CleanseScreenshot.accent(variant) }
            return CleanseScreenshot.background(variant)
        }
    }

    // MARK: Haptics

    /// The intro's tactile track, timed to the script.
    var hapticScript: [DSHaptics.Beat] {
        var beats: [DSHaptics.Beat] = []
        // Filling up: a tick for every other photo landing, heavier as the box fills.
        let landings = tiles.map(\.landTime).sorted()
        for (n, time) in landings.enumerated() where n.isMultiple(of: 2) {
            let u = Float(n) / Float(landings.count)
            beats.append(.tap(at: time - 0.03, intensity: 0.2 + 0.35 * u, sharpness: 0.55))
        }
        // Full: a heavy thud with the shudder.
        beats.append(.tap(at: CleanseScript.fillEnd + 0.02, intensity: 1, sharpness: 0.25))
        beats.append(.buzz(at: CleanseScript.fillEnd + 0.03, duration: 0.28, intensity: 0.55, sharpness: 0.1))
        // The beam: a fine sandy hiss with a crackle as each photo turns to dust.
        beats.append(.buzz(
            at: CleanseScript.sweepStart + 0.1,
            duration: CleanseScript.sweepEnd - CleanseScript.sweepStart - 0.2,
            intensity: 0.2, sharpness: 0.95
        ))
        for index in junk {
            let time = CleanseScript.time(atFront: tiles[index].chaosCenter.y + CleanseScript.band * 0.6)
            beats.append(.tap(at: time, intensity: 0.38, sharpness: 1))
        }
        // Settling: a soft knock as each row lands.
        for rank in 0..<(CleanseGeometry.rows - CleanseGeometry.firstKeptRow) {
            beats.append(.tap(
                at: CleanseScript.settleStart + Double(rank) * 0.075 + 0.2,
                intensity: 0.45 + 0.1 * Float(rank), sharpness: 0.4
            ))
        }
        // Done: a relieved double beat.
        beats.append(.tap(at: CleanseScript.settleEnd + 0.02, intensity: 0.55, sharpness: 0.3))
        beats.append(.tap(at: CleanseScript.settleEnd + 0.16, intensity: 0.9, sharpness: 0.2))
        // The free-space count: fine ticks that slow down with the number, then a crisp landing.
        for step in 1..<12 {
            let time = CleanseScript.countTime(at: Double(step) / 12)
            guard time > CleanseScript.settleEnd + 0.26 else { continue }
            beats.append(.tap(at: time, intensity: 0.14 + 0.012 * Float(step), sharpness: 0.85))
        }
        beats.append(.tap(at: CleanseScript.countStart + CleanseScript.countDuration + 0.02, intensity: 0.6, sharpness: 0.7))
        return beats
    }
}

/// Fake app screenshots for the junk pile. Accent × layout × theme differ for every variant below 15.
enum CleanseScreenshot {
    enum Layout { case article, chat, gallery }

    private static let accents: [SIMD3<Double>] = [
        SIMD3(0.23, 0.42, 1.0), SIMD3(0.18, 0.8, 0.48), SIMD3(1.0, 0.58, 0.2), SIMD3(1.0, 0.33, 0.52), SIMD3(0.56, 0.38, 1.0),
    ]

    static func accent(_ variant: Int) -> SIMD3<Double> { accents[variant % accents.count] }
    static func layout(_ variant: Int) -> Layout { [Layout.article, .chat, .gallery][variant % 3] }
    /// Every other one is a dark-mode app.
    static func isDark(_ variant: Int) -> Bool { variant % 2 == 1 }
    static func background(_ variant: Int) -> SIMD3<Double> {
        isDark(variant) ? SIMD3(0.11, 0.11, 0.13) : SIMD3(0.965, 0.965, 0.97)
    }
}

// MARK: - Math

enum CleanseMath {
    /// A damped spring from 0 to 1 (may overshoot), `t` seconds after it was let go.
    static func spring(_ t: Double, response: Double, damping: Double) -> Double {
        guard t > 0 else { return 0 }
        let w0 = 2 * Double.pi / response
        let wd = w0 * sqrt(1 - damping * damping)
        let decay = exp(-damping * w0 * t)
        return 1 - decay * (cos(wd * t) + damping * w0 / wd * sin(wd * t))
    }

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let k = min(1, max(0, (x - a) / (b - a)))
        return k * k * (3 - 2 * k)
    }
}

/// SplitMix64: a tiny seeded generator, so the pile is the same every launch.
struct CleanseRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func double(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }
    mutating func cgFloat(_ range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range, using: &self) }
    mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
}
