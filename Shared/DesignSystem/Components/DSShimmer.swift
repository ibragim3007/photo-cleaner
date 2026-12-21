import SwiftUI

/// A soft band of light that sweeps across a view now and then — the one sheen the flat
/// style allows, kept for the single thing Home asks you to tap first («Начните здесь»).
/// Off with Reduce Motion. Doesn't take touches.
private struct DSShimmer<S: Shape>: ViewModifier {
    let shape: S
    let isActive: Bool
    /// Pause between sweeps.
    var interval: Duration = .seconds(3.2)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 — the band waits left of the view; 1 — it has left on the right.
    @State private var progress: CGFloat = 0

    private static var sweep: Animation { .easeInOut(duration: 1.15) }

    func body(content: Content) -> some View {
        content
            .overlay {
                if isActive && !reduceMotion {
                    band
                        .clipShape(shape)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .task { await sweepForever() }
                }
            }
    }

    private var band: some View {
        GeometryReader { geo in
            let width = max(geo.size.width * 0.45, 60)
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(0.32), location: 0.5),
                    .init(color: .white.opacity(0), location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: width, height: geo.size.height * 2)
            .rotationEffect(.degrees(18))
            .offset(
                x: -width * 1.5 + (geo.size.width + width * 3) * progress,
                y: -geo.size.height / 2
            )
        }
    }

    private func sweepForever() async {
        // A beat after the screen settles, then every few seconds.
        try? await Task.sleep(for: .seconds(0.8))
        while !Task.isCancelled {
            withAnimation(Self.sweep) { progress = 1 }
            try? await Task.sleep(for: .seconds(1.15))
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { progress = 0 }
            try? await Task.sleep(for: interval)
        }
    }
}

extension View {
    /// Sweeps a soft light across the view, clipped to `shape`, while `isActive`.
    func dsShimmer(in shape: some Shape, isActive: Bool = true) -> some View {
        modifier(DSShimmer(shape: shape, isActive: isActive))
    }
}

#Preview {
    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        .fill(DS.Swatch.recommendation.fill)
        .frame(width: 170, height: 170)
        .dsShimmer(in: RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
        .padding()
}
