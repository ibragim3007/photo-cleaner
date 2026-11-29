import SwiftUI
import UIKit

// MARK: - Burst

/// One-shot particle burst fired when a card is thrown.
struct SwipeBurst: Identifiable {
    struct Particle: Identifiable {
        let id: Int
        let end: CGSize
        let size: CGFloat
        let spin: Double
        let isSparkle: Bool
    }

    let id = UUID()
    let direction: SwipeDirection
    let particles: [Particle]

    init(direction: SwipeDirection) {
        self.direction = direction
        let base = direction == .left ? Double.pi : 0
        particles = (0..<18).map { index in
            let angle = base + Double.random(in: -1.25...1.25)
            let distance = CGFloat.random(in: 70...180)
            return Particle(
                id: index,
                end: CGSize(width: cos(angle) * distance, height: sin(angle) * distance),
                size: .random(in: 8...22),
                spin: .random(in: -200...200),
                isSparkle: index % 3 != 0
            )
        }
    }
}

struct SwipeBurstView: View {
    let burst: SwipeBurst
    @State private var fired = false

    var body: some View {
        let swatch = burst.direction.swatch
        ZStack {
            ForEach(burst.particles) { particle in
                Group {
                    if particle.isSparkle {
                        DSSparkle().fill(swatch.gradient)
                    } else {
                        Circle().fill(.white)
                    }
                }
                .frame(width: particle.size, height: particle.size)
                .rotationEffect(.degrees(fired ? particle.spin : 0))
                .offset(fired ? particle.end : .zero)
                .scaleEffect(fired ? 0.2 : 1)
                .opacity(fired ? 0 : 1)
            }
        }
        .shadow(color: swatch.glow.opacity(0.6), radius: 6)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) { fired = true }
        }
    }
}

// MARK: - Ambient background

/// Screen background tinted by the current photo: a heavily blurred,
/// saturated copy that cross-fades as cards change.
struct SwipeAmbientBackground: View {
    let image: UIImage?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                DS.Palette.background

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 60)
                        .saturation(1.7)
                        .scaleEffect(1.4)
                        .opacity(colorScheme == .dark ? 0.8 : 0.65)
                        .id(ObjectIdentifier(image))
                        .transition(.opacity)
                }

                (colorScheme == .dark ? Color.black.opacity(0.3) : Color.white.opacity(0.3))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .animation(.easeInOut(duration: 0.7), value: image.map(ObjectIdentifier.init))
        .ignoresSafeArea()
    }
}
