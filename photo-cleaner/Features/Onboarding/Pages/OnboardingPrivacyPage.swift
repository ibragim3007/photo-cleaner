import SwiftUI

/// Right before photo access: the photos are checked on the iPhone and never leave it.
///
/// One picture tells it: a phone with a little gallery that's being scanned, a brand-blue
/// safe zone that closes around it and locks, and outside — a crossed-out cloud with
/// «Photos uploaded: 0». It plays once, then idles: the scan keeps sweeping inside the
/// phone and the dotted edge of the zone turns slowly. Settled at once under Reduce Motion.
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

            OnboardingFooter(title: String(localized: "Continue"), action: onContinue)
                .dsAppear(index: 3)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Illustration

/// Phone + safe zone + lock, and the crossed-out cloud outside it.
private struct PrivacyIllustration: View {
    static let size = CGSize(width: 360, height: 420)

    private static let zoneDiameter: CGFloat = 310
    /// The zone sits a little below the middle, leaving the top for the cloud chip.
    private static let zoneCenterY: CGFloat = 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showsZone = false
    @State private var edgeDrawn: CGFloat = 0
    @State private var isLocked = false
    @State private var showsChip = false
    @State private var isCrossedOut = false

    var body: some View {
        ZStack {
            zone
                .offset(y: Self.zoneCenterY)

            PrivacyPhone(scans: !reduceMotion)
                .onboardingPop(delay: 0.05, from: 0.85)
                .onboardingFloat(amplitude: 3, period: 6, delay: 2.4)
                .offset(y: Self.zoneCenterY)

            lock
                .offset(y: Self.zoneCenterY + Self.zoneDiameter / 2)

            UploadsChip(isCrossedOut: isCrossedOut)
                .scaleEffect(showsChip ? 1 : 0.9)
                .offset(y: showsChip ? 0 : -14)
                .opacity(showsChip ? 1 : 0)
                .offset(y: -Self.size.height / 2 + 24)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .task { await play() }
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
            showsChip = true
            isCrossedOut = true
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
        withAnimation(.spring(response: 0.55, dampingFraction: 0.75)) { showsChip = true }

        try? await Task.sleep(for: .seconds(0.4))
        withAnimation(.easeOut(duration: 0.3)) { isCrossedOut = true }
        DSHaptics.shared.play(.tap)
    }
}

// MARK: - Phone

/// A flat phone outline with a small gallery on its screen and a scan line sweeping it.
private struct PrivacyPhone: View {
    /// The scan line runs (off under Reduce Motion).
    let scans: Bool

    private static let width: CGFloat = 120
    private static let height: CGFloat = 232
    private static let radius: CGFloat = 28
    private static let tile: CGFloat = 30
    private static let gap: CGFloat = 7
    private static let columns = 3
    private static let rows = 5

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
                .frame(width: 30, height: 8)
                .padding(.top, 11)
                .padding(.bottom, 9)

            gallery

            Spacer(minLength: 0)

            Capsule()
                .fill(DS.Palette.textPrimary.opacity(0.85))
                .frame(width: 34, height: 4)
                .padding(.bottom, 9)
        }
        .frame(width: Self.width, height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .fill(DS.Palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .strokeBorder(DS.Palette.textPrimary, lineWidth: 3.5)
        )
    }

    private var gallery: some View {
        let columns = Array(repeating: GridItem(.fixed(Self.tile), spacing: Self.gap), count: Self.columns)
        return LazyVGrid(columns: columns, spacing: Self.gap) {
            ForEach(Array(Self.samples.prefix(Self.columns * Self.rows).enumerated()), id: \.offset) { index, sample in
                photo(sample)
                    .onboardingPop(delay: 0.18 + Double(index) * 0.035, from: 0.5)
            }
        }
        .frame(width: Self.tile * CGFloat(Self.columns) + Self.gap * CGFloat(Self.columns - 1))
        .overlay { PhoneScanLine(isActive: scans) }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func photo(_ sample: Sample) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(sample.swatch.soft)
            .overlay {
                DSMountain(peak: sample.peak, spread: 0.62)
                    .fill(sample.swatch.fill.opacity(0.7))
            }
            .overlay(alignment: .topTrailing) {
                if sample.sun {
                    Circle()
                        .fill(DS.Swatch.gold.fill)
                        .frame(width: 7, height: 7)
                        .padding(5)
                }
            }
            .frame(width: Self.tile, height: Self.tile)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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

// MARK: - Uploads chip

/// «Photos uploaded: 0» next to a cloud that gets crossed out; the zero lands with a little bounce.
private struct UploadsChip: View {
    let isCrossedOut: Bool

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            cloud
            Text("Photos uploaded:")
                .dsFont(DS.Typography.callout)
                .fontWeight(.medium)
                .foregroundStyle(DS.Palette.textPrimary)
            Text(verbatim: "0")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.Palette.accentInk)
                .scaleEffect(isCrossedOut ? 1 : 0.4)
                .opacity(isCrossedOut ? 1 : 0)
                .animation(.spring(response: 0.4, dampingFraction: 0.5), value: isCrossedOut)
        }
        .padding(.leading, DS.Spacing.xxs + 2)
        .padding(.trailing, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.xxs + 2)
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        .fixedSize()
    }

    private var cloud: some View {
        ZStack {
            Image(systemName: "cloud.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DS.Swatch.neutral.ink)

            Capsule()
                .fill(DS.Swatch.delete.ink)
                .frame(width: 2.8, height: 27)
                .scaleEffect(x: 1, y: isCrossedOut ? 1 : 0, anchor: .top)
                .rotationEffect(.degrees(-45))
        }
        .frame(width: 36, height: 36)
        .background(
            RoundedRectangle(cornerRadius: 36 * 0.32, style: .continuous)
                .fill(DS.Swatch.neutral.soft)
        )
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
