import SwiftUI

/// «Отличная работа»: a brand-blue thumbs-up with two small sparkles, straight on the
/// screen background — no tile.
///
/// It fades in, the thumb rises into place, then it all stays quiet: the thumb
/// gives a small nod now and then and the sparkles twinkle. Still under Reduce Motion.
struct TourCheerIllustration: View {
    var size: CGFloat = 148

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var showsThumb = false

    private let color = DS.Palette.accent

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            ZStack {
                Image(systemName: "hand.thumbsup.fill")
                    .font(.system(size: size * 0.62, weight: .semibold))
                    .foregroundStyle(color)
                    .rotationEffect(.degrees(showsThumb ? nod(at: t) : -18), anchor: .bottomLeading)
                    .offset(y: showsThumb ? 0 : size * 0.08)
                    .opacity(showsThumb ? 1 : 0)

                sparkle(size: size * 0.14, phase: 0, at: t)
                    .offset(x: size * 0.36, y: -size * 0.34)
                sparkle(size: size * 0.08, phase: 0.45, at: t)
                    .offset(x: size * 0.46, y: -size * 0.18)
            }
            .frame(width: size, height: size)
            .scaleEffect(isShown ? 1 : 0.88)
            .opacity(isShown ? 1 : 0)
        }
        .onAppear(perform: appear)
        .accessibilityHidden(true)
    }

    private func sparkle(size side: CGFloat, phase: Double, at t: TimeInterval) -> some View {
        DSSparkle()
            .fill(color)
            .frame(width: side, height: side)
            .scaleEffect(showsThumb ? twinkle(at: t, phase: phase) : 0.2)
            .opacity(showsThumb ? 1 : 0)
    }

    // MARK: Motion

    private func appear() {
        guard !reduceMotion else {
            isShown = true
            showsThumb = true
            return
        }
        withAnimation(.smooth(duration: 0.45)) { isShown = true }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.18)) { showsThumb = true }
    }

    /// A small nod every 3 s, upright in between.
    private func nod(at t: TimeInterval) -> Double {
        let cycle = t.truncatingRemainder(dividingBy: 3)
        guard cycle < 0.5 else { return 0 }
        return -sin(cycle / 0.5 * .pi) * 7
    }

    /// Sparkles breathe between 0.75 and 1, each on its own beat.
    private func twinkle(at t: TimeInterval, phase: Double) -> CGFloat {
        let wave = (sin((t / 1.6 + phase) * .pi * 2) + 1) / 2
        return 0.75 + 0.25 * CGFloat(wave)
    }
}

#Preview {
    VStack(spacing: 40) {
        TourCheerIllustration()
        TourCheerIllustration(size: 96)
    }
    .dsScreenBackground()
}
