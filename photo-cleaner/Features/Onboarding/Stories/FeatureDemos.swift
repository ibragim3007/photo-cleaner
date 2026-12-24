import AVFoundation
import SwiftUI

/// A playable demo of one feature on sample pictures. Nothing here touches the library.
/// Reports how far the user got (0…1) through `progress`; 1 means the demo is done.
struct FeatureDemo: View {
    let mode: AppMode
    @Binding var progress: CGFloat

    var body: some View {
        switch mode {
        case .swipePhotos, .swipeVideos: SwipeDemo(progress: $progress)
        case .similarPhotos, .junkPhotos, .tournament: SimilarDemo(progress: $progress)
        case .compressPhotos, .compressVideos, .livePhotos: VideoCompressDemo(progress: $progress)
        }
    }
}

// MARK: - Building blocks

/// Photo filling a rounded card with a hairline edge, like the real swipe deck.
/// `motion` plays over the picture, under the rim — a video clip, say.
/// Full-size ones are tagged «Пример», so nobody takes the picture for one of their own.
private struct DemoPhoto<Motion: View>: View {
    let name: String
    var radius: CGFloat
    @ViewBuilder var motion: Motion

    init(name: String, radius: CGFloat = DS.Radius.xl, @ViewBuilder motion: () -> Motion) {
        self.name = name
        self.radius = radius
        self.motion = motion()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        DS.Palette.surfaceMuted
            .overlay {
                Image(name)
                    .resizable()
                    .scaledToFill()
            }
            .overlay { motion }
            .overlay(alignment: .topLeading) { sampleTag }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline)
            }
    }

    /// Not on small tiles: there it would cover what the shots are compared by.
    private var sampleTag: some View {
        Text("demo.sample", comment: "Tag on a demo photo: it's an example, not the user's own")
            .dsFont(DS.Typography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(DS.Palette.textOnColor)
            .lineLimit(1)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 3)
            .background(Capsule().fill(DS.Palette.scrim))
            .padding(DS.Spacing.s)
            .opacity(radius < DS.Radius.xl ? 0 : 1)
            .accessibilityHidden(true)
    }
}

/// Flat surface capsule with a tinted icon: counters and verdicts above the demo.
private struct DemoChip: View {
    let icon: DSGlossyBadge.Icon
    let swatch: DS.Swatch
    let text: String

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            DemoIcon(icon: icon, size: 14, color: swatch.ink)
                .frame(width: 22, height: 22)
                .background(Circle().fill(swatch.soft))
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
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        .fixedSize()
        .animation(.snappy, value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// The demo's main action: a solid capsule in the action's color — reads as «tap me»,
/// unlike the neutral info chips.
/// Coming alive (disabled → enabled) it swells for a moment, so the change is seen;
/// with `nudgeAfter` it does the same once that long after it shows up, ready from the start.
private struct DemoActionButton: View {
    let icon: DSGlossyBadge.Icon
    let swatch: DS.Swatch
    let title: String
    var nudgeAfter: Duration?
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Bumped each time the button comes alive; drives the swell.
    @State private var wakes = 0

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                iconView
                Text(title)
                    .dsFont(DS.Typography.button)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .foregroundStyle(swatch.onFill)
            .padding(.horizontal, DS.Spacing.l)
            .frame(minHeight: 52)
            .background(Capsule().fill(swatch.fill))
            .contentShape(.capsule)
            .fixedSize()
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .opacity(isEnabled ? 1 : DS.Opacity.disabled)
        .keyframeAnimator(initialValue: 1.0, trigger: wakes) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            SpringKeyframe(1.12, duration: 0.2, spring: .snappy)
            SpringKeyframe(1.0, duration: 0.5, spring: .bouncy(duration: 0.5, extraBounce: 0.15))
        }
        .animation(.snappy, value: title)
        .animation(DS.Motion.standard, value: isEnabled)
        .onChange(of: isEnabled) { wasEnabled, isEnabled in
            guard !wasEnabled, isEnabled else { return }
            // A beat after whatever enabled it (the scan's check), so the two read apart.
            Task { await swell(after: .seconds(0.25)) }
        }
        .task {
            if let nudgeAfter { await swell(after: nudgeAfter) }
        }
    }

    private func swell(after delay: Duration) async {
        guard !reduceMotion else { return }
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled, isEnabled else { return }
        wakes += 1
    }

    private var iconView: some View {
        DemoIcon(icon: icon, size: 17, color: swatch.onFill)
    }
}

/// An SF Symbol or a custom glyph in one color.
private struct DemoIcon: View {
    let icon: DSGlossyBadge.Icon
    let size: CGFloat
    let color: Color

    var body: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .foregroundStyle(color)
        case .glyph(let glyph):
            DSGlyphView(glyph: glyph, size: size * 1.18, weight: 0.12, color: color)
        }
    }
}

/// A fingertip that presses and drags — shows the gesture without words.
private struct Fingertip: View {
    let pressed: CGFloat

    var body: some View {
        Circle()
            .fill(DS.Palette.textOnColor)
            .overlay(Circle().strokeBorder(DS.Palette.stroke, lineWidth: DS.Line.hairline))
            .frame(width: 34, height: 34)
            .overlay {
                // The press ring.
                Circle()
                    .strokeBorder(DS.Palette.textOnColor, lineWidth: DS.Line.emphasis)
                    .scaleEffect(1.5 - 0.3 * pressed)
                    .opacity(0.6 * pressed)
            }
            .scaleEffect(1.15 - 0.15 * pressed)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Largest 3:4 card that fits `container`, leaving `reserve` points of height free.
/// The main picture's size in every demo, so the photo sits in the same frame on each screen.
/// The reserve leaves room above for the peeking cards and around for the squeeze brackets.
private func demoCardSize(in container: CGSize) -> CGSize {
    let width = max(0, min(container.width * 0.8, (container.height - 28) * 0.75))
    return CGSize(width: width, height: width * 4 / 3)
}

/// One grid for every demo: the chip, the picture and the controls sit at the same heights
/// on each screen. The controls row is as tall as the footer button, so it lines up with
/// «Продолжить» when that takes over.
private struct DemoLayout<Chip: View, Stage: View, Controls: View>: View {
    @ViewBuilder var chip: Chip
    @ViewBuilder var stage: Stage
    @ViewBuilder var controls: Controls

    static var chipHeight: CGFloat { 32 }

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            chip
                .frame(height: Self.chipHeight)

            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Holds its height even when the controls are gone, so the picture never moves.
            Color.clear
                .frame(height: DS.Size.buttonHeight)
                .overlay { controls }
        }
    }
}

// MARK: - Swipe photos

private struct SwipeDemoCard: Identifiable, Equatable {
    let id: Int
    let image: String
    let bytes: Int64

    static let samples = [
        SwipeDemoCard(id: 0, image: "story-alley", bytes: 4_200_000),
        SwipeDemoCard(id: 1, image: "story-canoe", bytes: 3_600_000),
        SwipeDemoCard(id: 2, image: "story-pug", bytes: 2_900_000),
    ]
}

/// A small live deck: drag the top card left to delete, right to keep, or use the buttons.
/// Until the first swipe a ghost finger nudges the card both ways to show the gesture.
private struct SwipeDemo: View {
    @Binding var progress: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var remaining = SwipeDemoCard.samples
    @State private var flying: [FlyingDemoCard] = []
    @State private var drag: CGSize = .zero
    /// The ghost hint's push, as a share of the throw distance (−1…1).
    @State private var nudge: CGFloat = 0
    @State private var showsFinger = false
    @State private var isTouching = false
    /// Bumped when a touch ends, so the hint loop starts over.
    @State private var touches = 0
    @State private var freed: Int64 = 0
    @State private var deleted = 0
    @State private var kept = 0
    @State private var cardSize = CGSize(width: 240, height: 320)

    /// How far each card behind peeks out above the one in front.
    private let peek: CGFloat = 12
    private var total: Int { SwipeDemoCard.samples.count }
    private var swiped: Int { deleted + kept }
    private var isFinished: Bool { remaining.isEmpty && flying.isEmpty }
    private var threshold: CGFloat { max(80, cardSize.width * 0.34) }
    /// Where the top card is: the finger plus the hint.
    private var offset: CGSize { CGSize(width: drag.width + nudge * threshold, height: drag.height) }
    private var decision: SwipeDirection? { offset.width < -2 ? .left : offset.width > 2 ? .right : nil }
    private var decisionProgress: CGFloat { min(1, abs(offset.width) / threshold) }
    private var armed: SwipeDirection? { decisionProgress >= 1 && isTouching ? decision : nil }

    var body: some View {
        DemoLayout {
            chip
                .opacity(isFinished ? 0 : 1)
        } stage: {
            ZStack {
                if isFinished {
                    summary
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                } else {
                    pile
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { proxy in
                demoCardSize(in: proxy.size)
            } action: { size in
                cardSize = size
            }
        } controls: {
            buttons
                .opacity(isFinished ? 0 : 1)
                .allowsHitTesting(!isFinished)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: isFinished)
        .task(id: HintKey(swiped: swiped, touches: touches)) { await playHint() }
        .sensoryFeedback(.selection, trigger: armed) { _, new in new != nil }
    }

    // MARK: Chip

    /// Size of what was swiped away, from the first delete on. Just the minus: «освобождено»
    /// would read as if the user's own photos were gone. Until then its place stays empty,
    /// so the pile doesn't shift when it shows up.
    private var chip: some View {
        DemoChip(icon: .symbol("arrow.down"), swatch: .keep, text: "−\(DS.Format.bytes(freed))")
            .opacity(freed > 0 ? 1 : 0)
            .scaleEffect(freed > 0 ? 1 : 0.8)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: freed > 0)
            .accessibilityHidden(freed == 0)
    }

    // MARK: Pile

    private var pile: some View {
        ZStack {
            ForEach(Array(remaining.prefix(3).enumerated()).reversed(), id: \.element.id) { depth, card in
                pileCard(card, depth: depth)
                    // A thrown card leaves through `flying`, so its pile copy just goes.
                    .transition(.identity)
            }

            ForEach(flying) { card in
                FlyingDemoCardView(card: card, size: cardSize, threshold: threshold) {
                    flying.removeAll { $0.id == card.id }
                }
                .zIndex(10)
            }

            Fingertip(pressed: showsFinger ? 1 : 0)
                .offset(x: offset.width, y: cardSize.height * 0.34)
                .opacity(showsFinger ? 1 : 0)
                .zIndex(11)
        }
        .frame(width: cardSize.width, height: cardSize.height)
    }

    private func pileCard(_ card: SwipeDemoCard, depth: Int) -> some View {
        let isTop = depth == 0
        // Cards behind move one step forward as the top card is dragged away.
        let level = isTop ? 0 : max(0, CGFloat(depth) - decisionProgress)
        let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

        return SwipeDemoFace(
            card: card,
            decision: isTop ? decision : nil,
            progress: isTop ? decisionProgress : 0
        )
        .frame(width: cardSize.width, height: cardSize.height)
        // Cards behind are dimmed by their depth.
        .overlay { DS.Palette.scrim.opacity(0.6 * Double(min(level, 1))).clipShape(shape) }
        .scaleEffect(1 - 0.06 * level, anchor: .top)
        .offset(y: -peek * level)
        .rotationEffect(.degrees(isTop ? Double(offset.width / cardSize.width) * 16 : 0), anchor: .bottom)
        .offset(isTop ? offset : .zero)
        .zIndex(Double(3 - depth))
        .gesture(dragGesture, including: isTop ? .all : .none)
        .allowsHitTesting(isTop)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(!isTop)
        .accessibilityLabel("Sample photo, \(DS.Format.bytes(card.bytes))")
        .accessibilityHint("Swipe left to delete, right to keep")
        .accessibilityAction(named: "Delete") { throwTop(.left) }
        .accessibilityAction(named: "Keep") { throwTop(.right) }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if !isTouching {
                    isTouching = true
                    // The hint lets go; whatever push it had springs back.
                    withAnimation(.snappy(duration: 0.25)) {
                        nudge = 0
                        showsFinger = false
                    }
                }
                drag = CGSize(width: value.translation.width, height: value.translation.height * 0.3)
            }
            .onEnded { value in
                isTouching = false
                let width = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let flick = abs(predicted) > cardSize.width * 0.9 && (predicted < 0) == (width < 0)
                if abs(width) >= threshold || flick {
                    throwTop(width < 0 ? .left : .right)
                } else {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { drag = .zero }
                }
                touches += 1
            }
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: DS.Spacing.xxxl) {
            decisionButton(.left)
            decisionButton(.right)
        }
        .frame(maxWidth: .infinity)
    }

    private func decisionButton(_ direction: SwipeDirection) -> some View {
        let action = SwipeDeckStyle.photos[direction]
        let boost = decision == direction ? decisionProgress : 0
        return Button {
            throwTop(direction)
        } label: {
            SwipeActionBadge(icon: action.icon, swatch: action.swatch, size: 60)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.86))
        .scaleEffect(1 + 0.18 * boost)
        .disabled(remaining.isEmpty)
        .accessibilityLabel(action.accessibilityLabel)
    }

    // MARK: Summary

    /// No «освобождено» here: it was only a try-out, and the user's own photos are as they were.
    private var summary: some View {
        VStack(spacing: DS.Spacing.l) {
            SwipeActionBadge(icon: .symbol("checkmark"), swatch: .keep, size: 76)

            VStack(spacing: DS.Spacing.xxs) {
                Text("That's how it works")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Those were samples. Your photos are\u{00A0}untouched")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Actions

    private func throwTop(_ direction: SwipeDirection) {
        guard let card = remaining.first else { return }
        DSHaptics.shared.play(direction == .left ? .swipeDelete : .swipeKeep)

        // The card hands over to a flying copy right where it is now…
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            flying.append(FlyingDemoCard(card: card, direction: direction, start: offset))
            nudge = 0
            showsFinger = false
        }
        // …and the pile steps forward at once.
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            remaining.removeFirst()
            drag = .zero
            if direction == .left {
                deleted += 1
                freed += card.bytes
            } else {
                kept += 1
            }
            progress = CGFloat(deleted + kept) / CGFloat(total)
        }
    }

    // MARK: Hint

    private struct HintKey: Equatable {
        let swiped: Int
        let touches: Int
    }

    /// Ghost finger nudging the top card left, then right — until the user swipes once.
    private func playHint() async {
        guard !reduceMotion, swiped == 0 else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(touches == 0 ? 0.9 : 2.5))
            guard !Task.isCancelled, !isTouching, !remaining.isEmpty else { return }

            withAnimation(.easeOut(duration: 0.25)) { showsFinger = true }
            try? await Task.sleep(for: .seconds(0.3))
            for target: CGFloat in [-0.62, 0, 0.62, 0] {
                guard !Task.isCancelled, !isTouching else { return }
                withAnimation(.easeInOut(duration: 0.55)) { nudge = target }
                try? await Task.sleep(for: .seconds(target == 0 ? 0.5 : 0.85))
            }
            guard !Task.isCancelled, !isTouching else { return }
            withAnimation(.easeOut(duration: 0.25)) { showsFinger = false }
            try? await Task.sleep(for: .seconds(2.2))
        }
    }
}

private struct FlyingDemoCard: Identifiable {
    let id = UUID()
    let card: SwipeDemoCard
    let direction: SwipeDirection
    let start: CGSize
}

/// A thrown card, frozen on its decision, flying off the side it was thrown to.
private struct FlyingDemoCardView: View {
    let card: FlyingDemoCard
    let size: CGSize
    let threshold: CGFloat
    let onGone: () -> Void

    @State private var launched = false

    var body: some View {
        let offset = launched
            ? CGSize(width: card.direction.sign * size.width * 1.8, height: card.start.height + 40)
            : card.start
        SwipeDemoFace(
            card: card.card,
            decision: card.direction,
            progress: min(1, abs(offset.width) / threshold)
        )
        .frame(width: size.width, height: size.height)
        .rotationEffect(.degrees(Double(offset.width / size.width) * 16), anchor: .bottom)
        .offset(offset)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) {
                launched = true
            } completion: {
                onGone()
            }
        }
    }
}

/// One card's face: the photo with its size, plus the tint and stamp of the decision
/// it's being dragged toward.
private struct SwipeDemoFace: View {
    let card: SwipeDemoCard
    let decision: SwipeDirection?
    let progress: CGFloat

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        DemoPhoto(name: card.image)
            // Card chrome steps aside for the stamp, like the caption on the real deck.
            .overlay { chrome.opacity(Double(1 - progress)) }
            .overlay {
                if let decision {
                    let swatch = SwipeDeckStyle.photos[decision].swatch
                    // A flat scrim keeps the stamp readable; the edge takes the action's color.
                    ZStack {
                        DS.Palette.scrim
                        shape.strokeBorder(swatch.fill, lineWidth: 3)
                    }
                    .clipShape(shape)
                    .opacity(Double(progress))

                    stamp(decision)
                }
            }
    }

    private func stamp(_ decision: SwipeDirection) -> some View {
        let style = SwipeDeckStyle.photos[decision]
        return VStack(spacing: DS.Spacing.xs) {
            SwipeActionBadge(icon: style.icon, swatch: style.swatch, size: 62)
            Text(style.label)
                .dsFont(DS.Typography.cardTitle)
            if decision == .left {
                Text("−\(DS.Format.bytes(card.bytes))")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .opacity(0.9)
            }
        }
        .foregroundStyle(DS.Palette.textOnColor)
        .scaleEffect(0.55 + 0.45 * progress)
        .rotationEffect(.degrees(Double(decision.sign) * -14 * Double(1 - progress)))
        .opacity(Double(progress))
    }

    /// Size in the corner, like the caption on the real deck.
    private var chrome: some View {
        Text(DS.Format.bytes(card.bytes))
            .dsFont(DS.Typography.caption)
            .fontWeight(.semibold)
            .monospacedDigit()
            .foregroundStyle(DS.Palette.textOnColor)
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xxs + 1)
            .background(Capsule().fill(DS.Palette.scrim))
            .padding(DS.Spacing.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

// MARK: - Similar

/// Three near-identical shots: a quick scan picks the best one, the user may pick another,
/// then the copies go and the keeper takes the stage.
private struct SimilarDemo: View {
    @Binding var progress: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Shot {
        let image: String
        let bytes: Int64
        /// Why it is or isn't the best one.
        let note: String
    }

    private let shots = [
        Shot(image: "story-pug-blur", bytes: 3_100_000, note: String(localized: "demo.blurry", defaultValue: "Blurry", comment: "Tag on a demo photo")),
        Shot(image: "story-pug", bytes: 3_400_000, note: String(localized: "Sharp")),
        Shot(image: "story-pug-dark", bytes: 4_300_000, note: String(localized: "demo.dark", defaultValue: "Dark", comment: "Tag on a demo photo")),
    ]

    @State private var scan: CGFloat = 0
    @State private var scanned = false
    /// Starts on the sharp, well-lit one — the scan's pick.
    @State private var keeper = 1
    @State private var cleaned = false

    private var copies: Int { shots.count - 1 }
    private var freed: Int64 {
        shots.indices.filter { $0 != keeper }.reduce(0) { $0 + shots[$1].bytes }
    }

    var body: some View {
        DemoLayout {
            DemoChip(icon: .glyph(.copies), swatch: .lagoon, text: chipText)
        } stage: {
            GeometryReader { geo in
                stage(in: geo.size)
            }
        } controls: {
            actionButton
        }
        .task { await runScan() }
    }

    private var chipText: String {
        if !scanned { return String(localized: "Looking for similar…") }
        if cleaned { return String(localized: "−\(copies) copies · \(DS.Format.bytes(freed))") }
        return String(localized: "\(shots.count) similar shots")
    }

    /// Gone once the copies are deleted (the next demo comes up on its own);
    /// its space stays so the keeper doesn't jump.
    private var actionButton: some View {
        DemoActionButton(
            icon: .glyph(.trash),
            swatch: .delete,
            title: String(localized: "Delete \(copies) copies · \(DS.Format.bytes(freed))"),
            action: clean
        )
        .disabled(!scanned || cleaned)
        .opacity(cleaned ? 0 : 1)
        .accessibilityHidden(cleaned)
    }

    private func stage(in size: CGSize) -> some View {
        let gap: CGFloat = 10
        // Room at the edges for the badges hanging off the outer tiles.
        let tileWidth = max(0, min((size.width - gap * 2 - 20) / 3, size.height * 0.75))
        let tile = CGSize(width: tileWidth, height: tileWidth * 4 / 3)
        let big = demoCardSize(in: size)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)

        return ZStack {
            ForEach(shots.indices, id: \.self) { index in
                let isKeeper = index == keeper
                let gone = cleaned && !isKeeper
                let width = cleaned && isKeeper ? big.width : tile.width
                let x = cleaned
                    ? center.x + (isKeeper ? 0 : CGFloat(index - keeper) * tile.width * 0.35)
                    : center.x + CGFloat(index - 1) * (tile.width + gap)

                Button { pick(index) } label: {
                    shotView(index, isKeeper: isKeeper)
                        .frame(width: width, height: width * 4 / 3)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
                .disabled(!scanned || cleaned)
                .scaleEffect(gone ? 0.6 : 1)
                .opacity(gone ? 0 : 1)
                .position(x: x, y: center.y)
                .zIndex(isKeeper ? 1 : 0)
                .accessibilityLabel("Shot \(index + 1), \(shots[index].note.lowercased())")
                .accessibilityAddTraits(isKeeper && scanned ? .isSelected : [])
                .accessibilityHint(scanned && !cleaned ? Text("Keep this shot") : Text(verbatim: ""))
            }

            ScanBar(progress: scan, width: tile.width * 3 + gap * 2, height: tile.height)
                .position(center)
                .opacity(scan > 0 && !scanned ? 1 : 0)
        }
        .frame(width: size.width, height: size.height)
    }

    private func shotView(_ index: Int, isKeeper: Bool) -> some View {
        let judged = scanned && !cleaned
        let radius = cleaned ? DS.Radius.xl : DS.Radius.l
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        return DemoPhoto(name: shots[index].image, radius: radius)
            .saturation(judged && !isKeeper ? 0.35 : 1)
            .overlay {
                DS.Palette.scrim.opacity(judged && !isKeeper ? 0.8 : 0).clipShape(shape)
            }
            .overlay {
                shape.strokeBorder(DS.Swatch.keep.fill, lineWidth: 3)
                    .opacity(scanned && isKeeper ? 1 : 0)
            }
            .overlay(alignment: .topTrailing) {
                SwipeActionBadge(
                    icon: .symbol(isKeeper ? "checkmark" : "xmark"),
                    swatch: isKeeper ? .keep : .delete,
                    size: isKeeper ? 30 : 26
                )
                .scaleEffect(judged ? 1 : 0.01)
                .opacity(judged ? 1 : 0)
                .offset(x: 8, y: -8)
            }
            .overlay(alignment: .bottom) {
                Text(shots[index].note)
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(DS.Palette.textOnColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, DS.Spacing.xs)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(DS.Palette.scrim))
                    .padding(.bottom, DS.Spacing.xs)
                    .opacity(judged ? 1 : 0)
            }
    }

    // MARK: Actions

    private func runScan() async {
        guard !scanned else { return }
        if reduceMotion {
            scanned = true
            progress = max(progress, 0.4)
            return
        }
        try? await Task.sleep(for: .seconds(0.35))
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 1.1)) { scan = 1 }
        try? await Task.sleep(for: .seconds(1.15))
        guard !Task.isCancelled else { return }
        DSHaptics.shared.play(.tap)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) {
            scanned = true
            progress = max(progress, 0.4)
        }
    }

    private func pick(_ index: Int) {
        guard index != keeper else { return }
        DSHaptics.shared.play(.tap)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { keeper = index }
    }

    private func clean() {
        DSHaptics.shared.play(.delete)
        withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) {
            cleaned = true
            progress = 1
        }
    }
}

/// A flat line sweeping across the photos while they're compared, a tinted band behind it.
private struct ScanBar: View {
    let progress: CGFloat
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        DS.Swatch.lagoon.soft
        .frame(width: 46, height: height + 16)
        .overlay(alignment: .trailing) {
            Capsule().fill(DS.Swatch.lagoon.fill).frame(width: 3)
        }
        .offset(x: -width / 2 - 23 + (width + 46) * progress)
        .frame(width: width, height: height + 16)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension DemoPhoto where Motion == EmptyView {
    init(name: String, radius: CGFloat = DS.Radius.xl) {
        self.init(name: name, radius: radius) { EmptyView() }
    }
}

// MARK: - Compress video

/// One heavy video: «Сжать» squeezes it and the size rolls down; then a before / after
/// card on its frame lets the user drag the divider and see the picture stayed the same.
private struct VideoCompressDemo: View {
    @Binding var progress: CGFloat

    private enum Phase { case idle, squeezing, done }

    private let image = "story-waterfall"
    private let length = "2:47"
    private let before: Int64 = 1_600_000_000
    private let after: Int64 = 380_000_000
    /// Brand blue, like the app icon.
    private let swatch = DS.Swatch.ocean

    @State private var phase: Phase = .idle
    @State private var bytes = 1_600_000_000.0
    @State private var squeezed = false
    @State private var frame: UIImage?
    @State private var clip = DemoClip(resource: "story-waterfall")

    private var saving: Int { Int((Double(before - after) / Double(before) * 100).rounded()) }

    var body: some View {
        DemoLayout {
            chip
        } stage: {
            GeometryReader { geo in
                let card = demoCardSize(in: geo.size)
                ZStack {
                    if phase == .done {
                        PhotoCompareCard(
                            original: frame,
                            compressed: frame,
                            originalBytes: before,
                            compressedBytes: after,
                            isRendering: false,
                            swatch: swatch
                        )
                        .frame(width: card.width, height: card.height)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else {
                        video(card: card)
                            .transition(.opacity)
                    }

                    CornerBrackets(length: 26)
                        .stroke(swatch.fill, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .frame(width: card.width + (squeezed ? -16 : 28), height: card.height + (squeezed ? -16 : 28))
                        .opacity(squeezed ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        } controls: {
            actionButton
        }
        .task(id: phase) { await finishSqueeze() }
        .onAppear { frame = UIImage(named: image) }
        .onDisappear { clip.stop() }
    }

    /// How much smaller it got, once compressed. Until then its place stays empty, so the card doesn't shift.
    private var chip: some View {
        DemoChip(icon: .symbol("arrow.down"), swatch: .keep, text: String(localized: "Size −\(saving)%"))
            .opacity(phase == .done ? 1 : 0)
            .scaleEffect(phase == .done ? 1 : 0.8)
            .accessibilityHidden(phase != .done)
    }

    private func video(card: CGSize) -> some View {
        DemoPhoto(name: image) {
            if let player = clip.player {
                PlayerLayerView(player: player, gravity: .resizeAspectFill) { clip.markReady() }
                    .opacity(clip.isReady ? 1 : 0)
            }
        }
            .overlay { DemoVideoChrome(length: length, clip: clip) }
            .overlay(alignment: .bottom) {
                RollingBytes(value: bytes)
                    .padding(.horizontal, DS.Spacing.m)
                    .padding(.vertical, DS.Spacing.xs)
                    .background(Capsule().fill(DS.Palette.scrim))
                    // Above the scrubber.
                    .padding(.bottom, DS.Spacing.xl)
            }
            .frame(width: card.width, height: card.height)
            .scaleEffect(squeezed ? 0.92 : 1)
            .contentShape(Rectangle())
            .onTapGesture { if phase == .idle { clip.toggle() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sample video \(length), \(DS.Format.bytes(before))")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(clip.isPlaying ? Text("Pause") : Text("Play"))
            .accessibilityAction { if phase == .idle { clip.toggle() } }
    }

    /// Goes once the video is compressed: the before / after card takes its room,
    /// and «Продолжить» below leads on.
    @ViewBuilder
    private var actionButton: some View {
        if phase != .done {
            DemoActionButton(icon: .glyph(.squeeze), swatch: swatch, title: String(localized: "Compress"), nudgeAfter: .seconds(0.6), action: compress)
                .disabled(phase != .idle)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    // MARK: Actions

    private func compress() {
        guard phase == .idle else { return }
        DSHaptics.shared.play(.tap)
        clip.pause()
        // The before / after card shows the very frame the clip stopped on.
        Task { if let still = await clip.currentFrame() { frame = still } }
        phase = .squeezing
        withAnimation(.easeInOut(duration: 0.45)) { squeezed = true }
        withAnimation(.easeOut(duration: 1.3)) { bytes = Double(after) }
    }

    /// Lets go of the squeeze, then swaps in the before / after card.
    private func finishSqueeze() async {
        guard phase == .squeezing else { return }
        try? await Task.sleep(for: .seconds(0.5))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { squeezed = false }
        try? await Task.sleep(for: .seconds(0.9))
        guard !Task.isCancelled else { return }
        DSHaptics.shared.play(.save)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            phase = .done
            progress = 1
        }
    }
}

/// Length, play button and a scrubber — reads as «video» at a glance.
private struct DemoVideoChrome: View {
    let length: String
    let clip: DemoClip

    var body: some View {
        ZStack {
            VStack {
                HStack {
                    Spacer()
                    Text(length)
                        .dsFont(DS.Typography.caption)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textOnColor)
                        .padding(.horizontal, DS.Spacing.xs)
                        .padding(.vertical, DS.Spacing.xxs)
                        .background(Capsule().fill(DS.Palette.scrim))
                }
                Spacer()
                Capsule().fill(DS.Palette.scrim)
                    .frame(height: 3)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            // Sits at 30 % until the clip has been started.
                            Capsule().fill(DS.Palette.textOnColor).frame(width: geo.size.width * (clip.player == nil ? 0.3 : clip.progress))
                        }
                    }
            }
            .padding(DS.Spacing.s)

            Image(systemName: "play.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(DS.Palette.textOnColor)
                .frame(width: 52, height: 52)
                .background(Circle().fill(DS.Palette.scrim))
                .opacity(clip.isPlaying ? 0 : 1)
                .scaleEffect(clip.isPlaying ? 0.8 : 1)
                .animation(DS.Motion.standard, value: clip.isPlaying)
        }
        .accessibilityHidden(true)
    }
}

/// A short bundled clip, looped and muted. Nothing loads until play is first tapped.
@MainActor
@Observable
private final class DemoClip {
    private(set) var player: AVQueuePlayer?
    private(set) var isPlaying = false
    /// First frame is on screen — the player can cover the poster.
    private(set) var isReady = false
    /// 0…1 position in the current loop.
    private(set) var progress: Double = 0

    @ObservationIgnored private let resource: String
    @ObservationIgnored private var looper: AVPlayerLooper?
    @ObservationIgnored private var timeObserver: Any?

    init(resource: String) {
        self.resource = resource
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        if player == nil { load() }
        guard let player else { return }
        // Muted: mixes with the user's music instead of stopping it.
        VideoCardPlayback.configureAudio(muted: true)
        player.play()
        isPlaying = true
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func markReady() {
        guard player != nil, !isReady else { return }
        withAnimation(.easeOut(duration: 0.25)) { isReady = true }
    }

    /// Lets go of the player; the poster shows again.
    func stop() {
        pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        looper?.disableLooping()
        looper = nil
        player = nil
        isReady = false
        progress = 0
    }

    /// The frame on screen now.
    func currentFrame() async -> UIImage? {
        guard let item = player?.currentItem else { return nil }
        let generator = AVAssetImageGenerator(asset: item.asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        guard let image = try? await generator.image(at: item.currentTime()).image else { return nil }
        return UIImage(cgImage: image)
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "mp4") else { return }
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, let duration = self.player?.currentItem?.duration.seconds,
                      duration.isFinite, duration > 0, time.seconds.isFinite else { return }
                self.progress = min(1, max(0, time.seconds / duration))
            }
        }
        self.player = player
    }
}

/// «1,6 ГБ» that rolls smoothly down to «380 МБ» when its value is animated.
private struct RollingBytes: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(DS.Format.bytes(Int64(value)))
            .dsFont(DS.Typography.cardTitle)
            .monospacedDigit()
            .foregroundStyle(DS.Palette.textOnColor)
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

#Preview("Swipe") {
    @Previewable @State var progress: CGFloat = 0
    FeatureDemo(mode: .swipePhotos, progress: $progress)
        .padding()
        .background(OnboardingBackground())
        .preferredColorScheme(.dark)
}
