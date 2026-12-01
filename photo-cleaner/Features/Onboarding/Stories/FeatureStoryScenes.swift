import SwiftUI

/// Every scene is a pure function of `t` (seconds since the story started),
/// so pausing, skipping and Reduce Motion stills need no extra state.
struct FeatureStoryScene: View {
    let mode: AppMode
    let t: Double
    let size: CGSize

    var body: some View {
        switch mode {
        case .swipePhotos: SwipePhotosScene(t: t, size: size)
        case .swipeVideos: SwipeVideosScene(t: t, size: size)
        case .similarPhotos, .junkPhotos: SimilarScene(t: t, size: size)
        case .compressPhotos, .compressVideos: CompressScene(t: t, size: size)
        }
    }
}

// MARK: - Timing

private enum Curve {
    /// 0…1 progress of `t` between `start` and `end`.
    static func p(_ t: Double, _ start: Double, _ end: Double) -> CGFloat {
        CGFloat(min(1, max(0, (t - start) / (end - start))))
    }

    static func easeInOut(_ x: CGFloat) -> CGFloat { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
    static func easeIn(_ x: CGFloat) -> CGFloat { x * x * x }
    static func easeOut(_ x: CGFloat) -> CGFloat { 1 - pow(1 - x, 3) }

    /// Slight overshoot — for things that pop in.
    static func backOut(_ x: CGFloat) -> CGFloat {
        let c1: CGFloat = 1.9
        return 1 + (c1 + 1) * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }
}

private enum Layout {
    /// The segments live outside the scene now; no room to reserve.
    static let top: CGFloat = 0

    /// Main photo card: 3:4, as large as the stage allows.
    static func card(in size: CGSize) -> CGSize {
        let width = min(size.width * 0.78, (size.height - top - 56) * 0.75)
        return CGSize(width: width, height: width * 4 / 3)
    }

    static func center(in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2, y: top + 34 + (size.height - top - 34) / 2)
    }

    /// Chip row just under the segments.
    static func chipY(in size: CGSize) -> CGFloat { top + 18 }
}

/// «2,4 ГБ» with a Russian decimal comma.
private func gigabytes(_ value: Double, unit: String = "ГБ") -> String {
    String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",") + "\u{00A0}" + unit
}

// MARK: - Building blocks

/// Photo filling a rounded card with the glass rim of the real swipe deck.
private struct StoryPhoto: View {
    let name: String
    var zoom: CGFloat = 1

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        Color.black
            .overlay {
                Image(name)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(zoom)
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            }
    }
}

/// Glass capsule with a glossy badge — counters and verdicts on top of the scene.
private struct StoryChip: View {
    let icon: DSGlossyBadge.Icon
    let swatch: DS.Swatch
    let text: String

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            DSGlossyBadge(icon: icon, swatch: swatch, size: 22)
            Text(text)
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.numericText())
        }
        .padding(.leading, DS.Spacing.xxs + 1)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xxs + 1)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
    }
}

/// A fingertip that presses and drags — shows the gesture without words.
private struct Fingertip: View {
    let pressed: CGFloat

    var body: some View {
        Circle()
            .fill(.white.opacity(0.92))
            .frame(width: 34, height: 34)
            .overlay { Circle().strokeBorder(.white, lineWidth: 2).scaleEffect(1.5 - 0.3 * pressed).opacity(0.5 * pressed) }
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            .scaleEffect(1.15 - 0.15 * pressed)
    }
}

// MARK: - Swipe deck

private struct ScriptedSwipe {
    let start: Double
    let direction: SwipeDirection
    /// Line under the stamp, e.g. «−2,4 ГБ».
    var detail: String? = nil

    static let drag = 0.55
    static let fly = 0.35

    func dragProgress(_ t: Double) -> CGFloat { Curve.p(t, start, start + Self.drag) }
    func flyProgress(_ t: Double) -> CGFloat { Curve.p(t, start + Self.drag, start + Self.drag + Self.fly) }
}

/// A pile of cards; the scripted swipes throw them off one by one, like the real deck.
private struct ScriptedDeck<Overlay: View>: View {
    let images: [String]
    let swipes: [ScriptedSwipe]
    let t: Double
    let cardSize: CGSize
    var zoom: (Int) -> CGFloat = { _ in 1 }
    @ViewBuilder var overlay: (Int) -> Overlay

    var body: some View {
        ZStack {
            ForEach(images.indices, id: \.self) { index in
                card(index)
                    .zIndex(Double(images.count - index))
            }
            fingertip
                .zIndex(Double(images.count + 1))
        }
        .frame(width: cardSize.width, height: cardSize.height)
    }

    /// How many cards are still above this one (fractional while they fly away).
    private func depth(of index: Int) -> CGFloat {
        (0..<index).reduce(0) { sum, above in
            sum + (above < swipes.count ? 1 - swipes[above].flyProgress(t) : 1)
        }
    }

    private func card(_ index: Int) -> some View {
        let swipe = index < swipes.count ? swipes[index] : nil
        let drag = swipe.map { Curve.easeInOut($0.dragProgress(t)) } ?? 0
        let fly = swipe.map { Curve.easeIn($0.flyProgress(t)) } ?? 0
        let sign = swipe?.direction.sign ?? 0
        let depth = min(depth(of: index), 2)
        let style = SwipeDeckStyle.photos

        return StoryPhoto(name: images[index], zoom: zoom(index))
            // Card chrome steps aside for the stamp, like the caption on the real deck.
            .overlay { overlay(index).opacity(Double(1 - drag)) }
            .overlay {
                if let swipe {
                    let swatch = style[swipe.direction].swatch
                    ZStack {
                        swatch.glow.opacity(0.3)
                        RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                            .strokeBorder(swatch.gradient, lineWidth: 3)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
                    .opacity(Double(drag))
                    stamp(swipe, progress: drag)
                }
            }
            .overlay {
                Color.black.opacity(Double(min(depth, 1)) * 0.3)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
            }
            .frame(width: cardSize.width, height: cardSize.height)
            .shadow(color: .black.opacity(depth < 1.5 ? 0.35 : 0), radius: 20, y: 12)
            .scaleEffect(1 - 0.06 * depth)
            .offset(y: 16 * depth)
            .rotationEffect(.degrees(Double(sign) * (7 * drag + 12 * fly)), anchor: .bottom)
            .offset(x: sign * (cardSize.width * 0.2 * drag + cardSize.width * 1.5 * fly))
            .opacity(fly >= 1 || depth >= 2 ? 0 : 1)
    }

    private func stamp(_ swipe: ScriptedSwipe, progress: CGFloat) -> some View {
        let style = SwipeDeckStyle.photos[swipe.direction]
        return VStack(spacing: DS.Spacing.xs) {
            DSGlossyBadge(icon: style.icon, swatch: style.swatch, size: 62)
            Text(style.label)
                .dsFont(DS.Typography.cardTitle)
            if let detail = swipe.detail {
                Text(detail)
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
        .scaleEffect(0.55 + 0.45 * progress)
        .rotationEffect(.degrees(Double(swipe.direction.sign) * -14 * Double(1 - progress)))
        .opacity(Double(progress))
    }

    /// Presses on the top card a moment before each swipe and rides along with the drag.
    @ViewBuilder
    private var fingertip: some View {
        if let swipe = swipes.first(where: { t > $0.start - 0.3 && t < $0.start + ScriptedSwipe.drag + 0.15 }) {
            let press = Curve.easeOut(Curve.p(t, swipe.start - 0.3, swipe.start))
            let drag = Curve.easeInOut(swipe.dragProgress(t))
            let lift = Curve.p(t, swipe.start + ScriptedSwipe.drag, swipe.start + ScriptedSwipe.drag + 0.15)
            Fingertip(pressed: press)
                .offset(x: swipe.direction.sign * cardSize.width * 0.32 * drag, y: cardSize.height * 0.3)
                .opacity(Double(press * (1 - lift)))
        }
    }
}

// MARK: - 1. Swipe photos

private struct SwipePhotosScene: View {
    let t: Double
    let size: CGSize

    private let swipes = [
        ScriptedSwipe(start: 0.45, direction: .left, detail: "−4,2\u{00A0}МБ"),
        ScriptedSwipe(start: 2.05, direction: .right),
    ]

    var body: some View {
        ScriptedDeck(
            images: ["story-alley", "story-canoe", "story-pug"],
            swipes: swipes,
            t: t,
            cardSize: Layout.card(in: size)
        ) { _ in EmptyView() }
        .position(Layout.center(in: size))
    }
}

// MARK: - 2. Swipe videos

private struct SwipeVideosScene: View {
    let t: Double
    let size: CGSize

    private let images = ["story-hiker", "story-waterfall", "story-sea"]
    private let sizes = [2.4, 1.6, 0.9]
    private let lengths = ["4:12", "2:47", "1:05"]
    private let swipes = [
        ScriptedSwipe(start: 0.45, direction: .left, detail: "−2,4\u{00A0}ГБ"),
        ScriptedSwipe(start: 2.0, direction: .left, detail: "−1,6\u{00A0}ГБ"),
    ]

    var body: some View {
        ZStack {
            ScriptedDeck(
                images: images,
                swipes: swipes,
                t: t,
                cardSize: Layout.card(in: size),
                zoom: { 1.04 + 0.04 * CGFloat(sin(t * 0.9 + Double($0))) }
            ) { index in
                videoChrome(index)
            }
            .position(Layout.center(in: size))

            StoryChip(icon: .symbol("arrow.down"), swatch: .keep, text: "Освобождено \(gigabytes(freed))")
                .position(x: size.width / 2, y: Layout.chipY(in: size))
        }
    }

    /// Freed space ticks up as each card leaves.
    private var freed: Double {
        zip(swipes, sizes).reduce(0) { sum, pair in
            let (swipe, bytes) = pair
            let start = swipe.start + ScriptedSwipe.drag
            return sum + bytes * Double(Curve.easeOut(Curve.p(t, start, start + 0.5)))
        }
    }

    /// Size badge, play button and a moving scrubber — reads as «video» at a glance.
    private func videoChrome(_ index: Int) -> some View {
        ZStack {
            VStack {
                HStack {
                    Text(gigabytes(sizes[index]))
                        .dsFont(DS.Typography.caption)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.xs)
                        .padding(.vertical, DS.Spacing.xxs)
                        .background(Capsule().fill(DS.Swatch.sunset.gradient))
                    Spacer()
                    Text(lengths[index])
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 4)
                }
                Spacer()
                GeometryReader { geo in
                    let played = CGFloat((t * 0.12 + Double(index) * 0.3).truncatingRemainder(dividingBy: 1))
                    Capsule().fill(.white.opacity(0.3))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: geo.size.width * played)
                        }
                }
                .frame(height: 3)
            }
            .padding(DS.Spacing.s)

            Image(systemName: "play.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .glassEffect(.regular, in: .circle)
        }
    }
}

// MARK: - 3. Similar

private struct SimilarScene: View {
    let t: Double
    let size: CGSize

    /// The middle one is the sharp, well-lit keeper.
    private let images = ["story-pug-blur", "story-pug", "story-pug-dark"]
    private let best = 1

    var body: some View {
        let card = Layout.card(in: size)
        let center = Layout.center(in: size)
        let gap: CGFloat = 10
        let tileWidth = min((size.width - DS.Spacing.l * 2 - gap * 2) / 3, card.width * 0.62)
        let tile = CGSize(width: tileWidth, height: tileWidth * 4 / 3)

        let appear = Curve.p(t, 0, 0.45)
        let judge = Curve.backOut(Curve.p(t, 1.55, 1.95))
        let merge = Curve.easeInOut(Curve.p(t, 2.45, 3.05))

        ZStack {
            ForEach(images.indices, id: \.self) { index in
                let isBest = index == best
                let tileCenter = CGPoint(x: center.x + CGFloat(index - 1) * (tile.width + gap), y: center.y)
                let width = isBest ? tile.width + (card.width - tile.width) * merge : tile.width * (1 - 0.35 * merge)
                let x = isBest ? tileCenter.x : tileCenter.x + CGFloat(index - 1) * 30 * merge

                StoryPhoto(name: images[index])
                    .saturation(isBest ? 1 : 1 - 0.7 * Double(judge))
                    .overlay {
                        Color.black.opacity(isBest ? 0 : 0.35 * Double(min(judge, 1)))
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
                    }
                    .overlay {
                        if isBest {
                            RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                                .strokeBorder(DS.Swatch.keep.gradient, lineWidth: 3)
                                .opacity(Double(min(judge, 1)))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        DSGlossyBadge(
                            systemName: isBest ? "checkmark" : "xmark",
                            swatch: isBest ? .keep : .delete,
                            size: isBest ? 30 : 26
                        )
                        .scaleEffect(max(0.01, judge))
                        .offset(x: 8, y: -8)
                    }
                    .frame(width: width, height: width * 4 / 3)
                    .shadow(color: isBest ? DS.Swatch.keep.glow.opacity(0.45 * Double(min(judge, 1))) : .clear, radius: 18)
                    .scaleEffect(isBest ? 1 + 0.06 * judge * (1 - merge) : 1)
                    .opacity(Double(appear) * (isBest ? 1 : 1 - Double(merge)))
                    .offset(y: 14 * (1 - appear))
                    .position(x: x, y: tileCenter.y)
                    .zIndex(isBest ? 1 : 0)
            }

            ScanBar(progress: Curve.easeInOut(Curve.p(t, 0.5, 1.5)), width: tile.width * 3 + gap * 2, height: tile.height)
                .position(center)
                .opacity(t > 0.45 && t < 1.6 ? 1 : 0)

            StoryChip(icon: .glyph(.copies), swatch: .lagoon, text: chipText)
                .position(x: size.width / 2, y: Layout.chipY(in: size))
                .opacity(Double(Curve.p(t, 0.2, 0.5)))
        }
    }

    private var chipText: String {
        if t < 1.6 { return "Ищем похожие…" }
        if t < 2.6 { return "Лучший кадр найден" }
        return "−2 копии · 7,4\u{00A0}МБ"
    }
}

/// Bright line sweeping across the photos while they're compared.
private struct ScanBar: View {
    let progress: CGFloat
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        LinearGradient(
            colors: [DS.Swatch.lagoon.colors[0].opacity(0), DS.Swatch.lagoon.colors[0].opacity(0.45)],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(width: 46, height: height + 16)
        .overlay(alignment: .trailing) {
            Capsule().fill(.white).frame(width: 2).shadow(color: DS.Swatch.lagoon.glow, radius: 6)
        }
        .offset(x: -width / 2 - 23 + (width + 46) * progress)
        .frame(width: width, height: height + 16)
        .clipped()
        .allowsHitTesting(false)
    }
}

// MARK: - 4. Compress

private struct CompressScene: View {
    let t: Double
    let size: CGSize

    private let before = 12.4
    private let after = 2.1

    var body: some View {
        let card = Layout.card(in: size)
        let center = Layout.center(in: size)

        let squeeze = Curve.p(t, 0.3, 1.1)
        let scale = 1 - 0.07 * sin(.pi * squeeze)
        let count = Curve.easeOut(Curve.p(t, 0.5, 1.8))
        let current = before - (before - after) * Double(count)
        let saved = Curve.backOut(Curve.p(t, 1.8, 2.15))
        let compare = Curve.easeInOut(Curve.p(t, 2.3, 3.1))

        ZStack {
            StoryPhoto(name: "story-fjord")
                .overlay { compareOverlay(progress: compare, card: card) }
                .frame(width: card.width, height: card.height)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 12)
                .scaleEffect(scale)
                .position(center)

            CornerBrackets(length: 26)
                .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .frame(width: card.width + 28 - 40 * sin(.pi * squeeze), height: card.height + 28 - 40 * sin(.pi * squeeze))
                .opacity(Double(sin(.pi * squeeze)))
                .shadow(color: DS.Swatch.sky.glow, radius: 8)
                .position(center)

            HStack(spacing: DS.Spacing.xs) {
                Text(gigabytes(current, unit: "МБ"))
                    .dsFont(DS.Typography.cardTitle)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                if saved > 0 {
                    Text("−83%")
                        .dsFont(DS.Typography.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.xs)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(DS.Swatch.keep.gradient))
                        .fixedSize()
                        .scaleEffect(saved)
                        .opacity(Double(min(saved, 1)))
                }
            }
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.xs)
            .glassEffect(.regular, in: .capsule)
            .fixedSize()
            .position(x: center.x, y: center.y + card.height / 2 - 30)
        }
    }

    /// «До / После» split: the divider slides in and both halves look the same — that's the point.
    @ViewBuilder
    private func compareOverlay(progress: CGFloat, card: CGSize) -> some View {
        if progress > 0 {
            let x = card.width * (1 - 0.5 * progress)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(.white)
                    .frame(width: 2, height: card.height)
                    .shadow(color: .black.opacity(0.4), radius: 4)
                    .offset(x: x - 1)
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .frame(width: 34, height: 34)
                    .glassEffect(.regular, in: .circle)
                    .offset(x: x - 17, y: card.height * 0.42)
                compareLabel("До\u{00A0}· 12,4\u{00A0}МБ")
                    .offset(x: DS.Spacing.s, y: DS.Spacing.s)
                    .opacity(Double(progress))
                compareLabel("После\u{00A0}· 2,1\u{00A0}МБ")
                    .offset(x: x + DS.Spacing.xs, y: DS.Spacing.s)
                    .opacity(Double(progress))
            }
            .frame(width: card.width, height: card.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        }
    }

    private func compareLabel(_ text: String) -> some View {
        Text(text)
            .dsFont(DS.Typography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(.white)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 3)
            .background(Capsule().fill(.black.opacity(0.45)))
            .fixedSize()
    }
}

/// Four corner marks of a viewfinder — the «squeeze» frame.
private struct CornerBrackets: Shape {
    let length: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX, y: rect.minY), 1, 1),
            (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
        ]
        for (point, dx, dy) in corners {
            path.move(to: CGPoint(x: point.x + dx * length, y: point.y))
            path.addLine(to: point)
            path.addLine(to: CGPoint(x: point.x, y: point.y + dy * length))
        }
        return path
    }
}
