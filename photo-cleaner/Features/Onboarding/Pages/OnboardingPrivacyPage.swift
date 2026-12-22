import SwiftUI

/// Right before photo access: the photos are checked on the iPhone and never leave it.
///
/// One picture tells it: a phone with a little gallery that's being scanned and a brand-blue
/// safe zone that closes around it and locks. Then the photos try to get out: one after another
/// they fly off, bump into the edge of the real iPhone — felt as a knock — and come back
/// (`PrivacyPhotoFlight`). Settled at once, with no flights, under Reduce Motion.
struct OnboardingPrivacyPage: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            OnboardingTitle(
                title: String(localized: "Your photos stay on your iPhone"),
                subtitle: String(localized: "We check them right on your phone and never upload them anywhere")
            )
            .onboardingHeading()
            .dsAppear(index: 1)

            OnboardingHero(designSize: PrivacyIllustration.size) { PrivacyIllustration() }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.vertical, DS.Spacing.l)
                .frame(maxHeight: .infinity)
                // Photos fly over the title and the button on their way to the screen's edges.
                .allowsHitTesting(false)
                .zIndex(1)

            OnboardingFooter(title: String(localized: "Continue"), action: onContinue)
                .dsAppear(index: 3)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Illustration

/// Phone + safe zone + lock, and the photos bouncing off the edges of the screen.
private struct PrivacyIllustration: View {
    static let size = CGSize(width: 360, height: 352)

    private static let zoneDiameter: CGFloat = 310
    /// The zone sits a little above the middle, leaving room for the lock on its lower edge.
    private static let zoneCenterY: CGFloat = -14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showsZone = false
    @State private var edgeDrawn: CGFloat = 0
    @State private var isLocked = false
    /// The zone is locked and settled: photos may try to leave.
    @State private var isGuarding = false
    @State private var flights: [PrivacyPhotoFlight] = []
    /// Haptic tracks of the photos in the air: at most two are out at once.
    @State private var knocks: [DSHaptics.Playback] = []
    /// The drawn phone on the screen, for finding the screen's edges from it.
    @State private var phoneFrame: CGRect = .zero

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            zone
                .offset(y: Self.zoneCenterY)

            PrivacyPhone(scans: !reduceMotion, flights: flights)
                .onboardingPop(delay: 0.05, from: 0.85)
                .onboardingFloat(amplitude: 3, period: 6, delay: 2.4)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { phoneFrame = $0 }
                .offset(y: Self.zoneCenterY)
                .zIndex(1)

            lock
                .offset(y: Self.zoneCenterY + Self.zoneDiameter / 2)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .task { await play() }
        .task(id: isGuarding && scenePhase == .active) {
            guard isGuarding, scenePhase == .active else { return }
            await sendPhotos()
        }
        .onDisappear { knocks.forEach { $0.stop() } }
    }

    // MARK: Parts

    /// A soft brand-blue disc with a dotted edge that draws itself round, then turns slowly.
    private var zone: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || edgeDrawn < 1)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate * 6
            ZStack {
                Circle()
                    .fill(DS.Palette.accentSoft)
                    .scaleEffect(showsZone ? 1 : 0.55)
                    .opacity(showsZone ? 1 : 0)

                Circle()
                    .trim(from: 0, to: edgeDrawn)
                    .stroke(DS.Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 11]))
                    // Starts and ends at the lock, at the bottom.
                    .rotationEffect(.degrees(90 + turn.truncatingRemainder(dividingBy: 360)))
            }
            .frame(width: Self.zoneDiameter, height: Self.zoneDiameter)
        }
    }

    /// Opens up, then snaps shut once the zone has closed.
    private var lock: some View {
        ZStack {
            OnboardingIconBadge(icon: .glyph(isLocked ? .lock : .unlock), swatch: .ocean, filled: true, size: 54)
                .id(isLocked)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
        }
        .frame(width: 54, height: 54)
        // A ring in the zone's ground cuts the badge out of the dotted edge.
        .background(Circle().fill(DS.Palette.background).padding(-5))
        .scaleEffect(showsZone ? (isLocked ? 1 : 0.86) : 0.3)
        .opacity(showsZone ? 1 : 0)
    }

    // MARK: Script

    private func play() async {
        guard !reduceMotion else {
            showsZone = true
            edgeDrawn = 1
            isLocked = true
            return
        }
        // Phone and its photos land first.
        try? await Task.sleep(for: .seconds(0.9))
        withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { showsZone = true }
        withAnimation(.easeInOut(duration: 0.9)) { edgeDrawn = 1 }

        try? await Task.sleep(for: .seconds(0.95))
        withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { isLocked = true }
        DSHaptics.shared.play(.save)

        try? await Task.sleep(for: .seconds(0.45))
        guard !Task.isCancelled else { return }
        isGuarding = true
    }

    /// Sends one photo after another to the edges of the screen for as long as the page is up.
    private func sendPhotos() async {
        for index in 0... {
            launch(PrivacyPhotoFlight.program[index % PrivacyPhotoFlight.program.count])
            try? await Task.sleep(for: .seconds(1.25))
            guard !Task.isCancelled else { return }
        }
    }

    private func launch(_ plan: (tile: Int, targets: [PrivacyPhotoFlight.Target])) {
        guard phoneFrame.width > 0, let bounds = PrivacyPhotoFlight.screenBounds,
              !flights.contains(where: { $0.tile == plan.tile }) else { return }
        // The illustration may be scaled down: the screen in the drawn phone's own points.
        let scale = phoneFrame.width / PrivacyPhone.size.width
        let screen = CGRect(
            x: (bounds.minX - phoneFrame.minX) / scale,
            y: (bounds.minY - phoneFrame.minY) / scale,
            width: bounds.width / scale,
            height: bounds.height / scale
        )
        func flight(from start: Date) -> PrivacyPhotoFlight {
            PrivacyPhotoFlight(
                tile: plan.tile,
                home: PrivacyPhone.center(ofTile: plan.tile),
                targets: plan.targets,
                screen: screen,
                start: start
            )
        }
        // Starting the haptic engine takes a moment: the photo leaves once its track is running.
        if let track = DSHaptics.shared.play(script: flight(from: .now).beats) {
            knocks = knocks.suffix(1) + [track]
        }
        let launched = flight(from: .now)
        flights.append(launched)
        Task {
            try? await Task.sleep(for: .seconds(launched.duration))
            flights.removeAll { $0.id == launched.id }
        }
    }
}

// MARK: - Phone

/// A flat phone outline with a small gallery on its screen and a scan line sweeping it.
private struct PrivacyPhone: View {
    /// The scan line runs (off under Reduce Motion).
    let scans: Bool
    /// Photos that are out: their places in the gallery stay empty meanwhile.
    var flights: [PrivacyPhotoFlight] = []

    static let size = CGSize(width: 120, height: 232)
    private static let radius: CGFloat = 28
    private static let tile: CGFloat = 30
    private static let gap: CGFloat = 7
    private static let columns = 3
    private static let rows = 5
    private static let cameraHeight: CGFloat = 8
    private static let cameraTop: CGFloat = 11
    private static let cameraBottom: CGFloat = 9
    private static var galleryWidth: CGFloat { tile * CGFloat(columns) + gap * CGFloat(columns - 1) }

    /// A photo's place in the gallery, in the phone's coordinates.
    static func center(ofTile index: Int) -> CGPoint {
        CGPoint(
            x: (size.width - galleryWidth) / 2 + tile / 2 + CGFloat(index % columns) * (tile + gap),
            y: cameraTop + cameraHeight + cameraBottom + tile / 2 + CGFloat(index / columns) * (tile + gap)
        )
    }

    /// A sample photo: its colors, where the hill peaks and whether there's a sun.
    private struct Sample {
        let swatch: DS.Swatch
        let peak: CGPoint
        let sun: Bool
    }

    private static let samples: [Sample] = {
        let swatches: [DS.Swatch] = [.ocean, .lagoon, .sunset, .sky, .amber, .grape, .keep, .ocean, .sunset, .lagoon, .sky, .grape, .amber, .keep, .ocean]
        return swatches.enumerated().map { index, swatch in
            let x = [0.3, 0.62, 0.45, 0.7, 0.38][index % 5]
            let y = [0.5, 0.42, 0.58, 0.48, 0.4][(index / 2) % 5]
            return Sample(swatch: swatch, peak: CGPoint(x: x, y: y), sun: index % 3 == 0)
        }
    }()

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(DS.Palette.textPrimary)
                .frame(width: 30, height: Self.cameraHeight)
                .padding(.top, Self.cameraTop)
                .padding(.bottom, Self.cameraBottom)

            gallery

            Spacer(minLength: 0)

            Capsule()
                .fill(DS.Palette.textPrimary.opacity(0.85))
                .frame(width: 34, height: 4)
                .padding(.bottom, 9)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(
            RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .fill(DS.Palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .strokeBorder(DS.Palette.textPrimary, lineWidth: 3.5)
        )
        .overlay {
            PrivacyFlightLayer(flights: flights, restSide: Self.tile) { index, side in
                photo(Self.samples[index], side: side)
            }
        }
    }

    private var gallery: some View {
        let columns = Array(repeating: GridItem(.fixed(Self.tile), spacing: Self.gap), count: Self.columns)
        return LazyVGrid(columns: columns, spacing: Self.gap) {
            ForEach(Array(Self.samples.prefix(Self.columns * Self.rows).enumerated()), id: \.offset) { index, sample in
                photo(sample, side: Self.tile)
                    .opacity(flights.contains { $0.tile == index } ? 0 : 1)
                    .background {
                        RoundedRectangle(cornerRadius: Self.tile * 0.2, style: .continuous)
                            .fill(DS.Palette.surfaceMuted)
                    }
                    .onboardingPop(delay: 0.18 + Double(index) * 0.035, from: 0.5)
            }
        }
        .frame(width: Self.galleryWidth)
        .overlay { PhoneScanLine(isActive: scans) }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func photo(_ sample: Sample, side: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: side * 0.2, style: .continuous)
            .fill(sample.swatch.soft)
            .overlay {
                DSMountain(peak: sample.peak, spread: 0.62)
                    .fill(sample.swatch.fill.opacity(0.7))
            }
            .overlay(alignment: .topTrailing) {
                if sample.sun {
                    Circle()
                        .fill(DS.Swatch.gold.fill)
                        .frame(width: side * 0.23, height: side * 0.23)
                        .padding(side / 6)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.2, style: .continuous))
    }
}

/// A brand-blue line that sweeps down the phone's gallery: the check happens right here.
private struct PhoneScanLine: View {
    let isActive: Bool

    @State private var isDown = false
    @State private var isShown = false

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(DS.Palette.accent)
                .frame(height: 3)
                .offset(y: isDown ? geo.size.height : -3)
        }
        .opacity(isActive && isShown ? 1 : 0)
        .allowsHitTesting(false)
        .task {
            guard isActive else { return }
            // Once the photos are in.
            try? await Task.sleep(for: .seconds(0.75))
            withAnimation(.easeOut(duration: 0.3)) { isShown = true }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: false)) { isDown = true }
        }
    }
}

#Preview {
    OnboardingPrivacyPage {}
        .background(OnboardingBackground())
}

#Preview("Dark") {
    OnboardingPrivacyPage {}
        .background(OnboardingBackground())
        .preferredColorScheme(.dark)
}
