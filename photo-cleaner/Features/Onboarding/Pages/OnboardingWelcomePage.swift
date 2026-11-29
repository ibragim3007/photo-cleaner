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

    // MARK: Hero — the three main modes as fanned glossy tiles

    private var hero: some View {
        ZStack {
            modeTile(.swipeVideos, side: 150, illustration: 112)
                .rotationEffect(.degrees(-12))
                .onboardingFloat(amplitude: 9, tilt: -1.5, period: 6, delay: 0.4)
                .offset(x: -92, y: 6)
                .onboardingPop(delay: 0.15, from: 0.5)

            modeTile(.similarPhotos, side: 132, illustration: 98)
                .rotationEffect(.degrees(-4))
                .onboardingFloat(amplitude: 7, tilt: 1.5, period: 5.4, delay: 1.1)
                .offset(x: -6, y: 118)
                .onboardingPop(delay: 0.35, from: 0.5)

            modeTile(.swipePhotos, side: 196, illustration: 156, sparkles: true)
                .rotationEffect(.degrees(8))
                .onboardingFloat(amplitude: 11, tilt: 1, period: 5)
                .offset(x: 66, y: -48)
                .onboardingPop(delay: 0.25, from: 0.5)

            if let storage {
                StorageChip(storage: storage, mode: .alarm)
                    .onboardingFloat(amplitude: 5, period: 4.6, delay: 0.8)
                    .offset(x: -96, y: -138)
                    .onboardingPop(delay: 0.7)
            }

            DSSparkles(size: 22)
                .onboardingFloat(amplitude: 6, period: 3.2)
                .offset(x: -40, y: -120)
                .onboardingPop(delay: 0.9)
            DSSparkles(size: 16)
                .onboardingFloat(amplitude: 5, period: 3.8, delay: 0.6)
                .offset(x: 150, y: 96)
                .onboardingPop(delay: 1.05)
        }
    }

    private func modeTile(_ mode: AppMode, side: CGFloat, illustration: CGFloat, sparkles: Bool = false) -> some View {
        ModeIllustration(mode: mode, size: illustration, showsSparkles: sparkles)
            .frame(width: side, height: side)
            .dsGlossy(mode.swatch, radius: side * 0.24)
    }
}

#Preview {
    OnboardingWelcomePage {}
        .background(OnboardingBackground(swatch: .ocean))
}
