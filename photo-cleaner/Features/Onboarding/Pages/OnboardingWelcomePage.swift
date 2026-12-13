import SwiftUI

/// Step 1: what the app is, in one line.
struct OnboardingWelcomePage: View {
    let onContinue: () -> Void

    @State private var storage: DeviceStorage?

    var body: some View {
        VStack(spacing: 0) {
            brand
                .dsAppear(index: 0)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.s)

            Spacer(minLength: DS.Spacing.m)

            OnboardingHero(designSize: CGSize(width: 360, height: 380)) { hero }
                .padding(.horizontal, DS.Spacing.screen)

            Spacer(minLength: DS.Spacing.l)

            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                Text("Освободите память iPhone")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .tracking(-0.8)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .dsAppear(index: 2)

                HStack(spacing: DS.Spacing.xs) {
                    DSGlyphView(glyph: .shield, size: 16, weight: 0.11, style: DS.Swatch.ocean.gradient)
                    Text("Фото не покидают ваш iPhone")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .dsAppear(index: 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Spacing.screen + DS.Spacing.xxs)
            .padding(.bottom, DS.Spacing.xl)

            OnboardingFooter(title: "Начать", action: onContinue)
                .dsAppear(index: 4)
        }
        .task { storage = DeviceStorage.current() }
    }

    private var brand: some View {
        HStack(spacing: DS.Spacing.s) {
            Image("BrandMark")
                .resizable()
                .scaledToFill()
                .frame(width: DS.Size.brandMark, height: DS.Size.brandMark)
                .clipShape(RoundedRectangle(cornerRadius: DS.Size.brandMark * 0.26, style: .continuous))
                .shadow(color: DS.Swatch.ocean.glow.opacity(0.35), radius: 8, y: 4)
                .accessibilityHidden(true)
            Text("Photo Cleaner")
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)
            Spacer()
        }
    }

    // MARK: Hero — a messy pile of real-looking photos: some to keep, some for the bin

    private var hero: some View {
        ZStack {
            photoCard("welcome-lake", width: 124)
                .rotationEffect(.degrees(-14))
                .onboardingFloat(amplitude: 7, tilt: -1.5, period: 6, delay: 0.4)
                .offset(x: -110, y: 22)
                .onboardingPop(delay: 0.15, from: 0.5)

            photoCard("welcome-sunrise", width: 124)
                .rotationEffect(.degrees(13))
                .onboardingFloat(amplitude: 8, tilt: 1.5, period: 5.6, delay: 0.9)
                .offset(x: 110, y: 30)
                .onboardingPop(delay: 0.25, from: 0.5)

            photoCard("welcome-volcano", width: 100)
                .rotationEffect(.degrees(8))
                .onboardingFloat(amplitude: 6, tilt: 1, period: 5.2, delay: 1.3)
                .offset(x: 84, y: -112)
                .onboardingPop(delay: 0.3, from: 0.5)

            photoCard("welcome-kitten", width: 168, badge: .keep)
                .rotationEffect(.degrees(-3))
                .onboardingFloat(amplitude: 10, tilt: 1, period: 5)
                .offset(x: 0, y: -10)
                .onboardingPop(delay: 0.4, from: 0.5)

            photoCard("welcome-beagle", width: 108, badge: .delete)
                .rotationEffect(.degrees(-9))
                .onboardingFloat(amplitude: 6, tilt: -1, period: 4.8, delay: 0.6)
                .offset(x: -74, y: 112)
                .onboardingPop(delay: 0.55, from: 0.5)

            if let storage {
                StorageChip(storage: storage, mode: .alarm)
                    .onboardingFloat(amplitude: 5, period: 4.6, delay: 0.8)
                    .offset(x: -96, y: -138)
                    .onboardingPop(delay: 0.7)
            }

            DSSparkles(size: 22)
                .onboardingFloat(amplitude: 6, period: 3.2)
                .offset(x: -6, y: -150)
                .onboardingPop(delay: 0.9)
            DSSparkles(size: 16)
                .onboardingFloat(amplitude: 5, period: 3.8, delay: 0.6)
                .offset(x: 150, y: 120)
                .onboardingPop(delay: 1.05)
        }
    }

    private enum PhotoBadge { case keep, delete }

    /// A 3:4 photo print with the glossy light rim, a soft drop shadow and an optional verdict badge.
    private func photoCard(_ image: String, width: CGFloat, badge: PhotoBadge? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.13, style: .continuous)
        return Image(image)
            .resizable()
            .scaledToFill()
            .frame(width: width, height: width * 4 / 3)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.7), .white.opacity(0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.5
                )
            }
            .shadow(color: .black.opacity(0.22), radius: 16, y: 10)
            .overlay(alignment: .topTrailing) {
                if let badge {
                    verdictBadge(badge, size: width * 0.24)
                        .offset(x: width * 0.08, y: -width * 0.08)
                }
            }
    }

    @ViewBuilder
    private func verdictBadge(_ badge: PhotoBadge, size: CGFloat) -> some View {
        switch badge {
        case .keep:
            DSGlossyBadge(systemName: "heart.fill", swatch: .keep, size: size)
        case .delete:
            DSGlossyBadge(glyph: .trash, swatch: .delete, size: size)
        }
    }
}

#Preview {
    OnboardingWelcomePage {}
        .background(OnboardingBackground(swatch: .ocean))
}
