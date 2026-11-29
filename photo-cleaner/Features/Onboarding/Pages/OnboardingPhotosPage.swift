import Photos
import SwiftUI

/// Step 3: photo library access. Once granted, the grid fills with the user's latest photos.
struct OnboardingPhotosPage: View {
    let onContinue: () -> Void

    @State private var status = PhotoManager.shared.currentAuthorization()
    @State private var isRequesting = false
    @State private var thumbnails: [UIImage] = []
    @State private var revealsBadges = false

    private static let gridCount = 9
    private static let cell: CGFloat = 70

    var body: some View {
        VStack(spacing: 0) {
            OnboardingHero(designSize: CGSize(width: 340, height: 330)) { hero }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.s)
                .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: DS.Spacing.l) {
                OnboardingTitle(title: "Доступ к фото")
                    .dsAppear(index: 1)

                VStack(spacing: DS.Spacing.s) {
                    OnboardingPoint(icon: .glyph(.shield), swatch: .sky, text: "Анализ идёт только на iPhone")
                        .dsAppear(index: 2)
                    OnboardingPoint(icon: .symbol("checkmark"), swatch: .sky, text: "Удаляем только после вашего «да»")
                        .dsAppear(index: 3)
                }
            }
            .padding(.horizontal, DS.Spacing.screen + DS.Spacing.xxs)
            .padding(.bottom, DS.Spacing.xl)

            OnboardingFooter(
                title: status == .notDetermined ? "Разрешить доступ" : "Продолжить",
                swatch: .sky,
                isBusy: isRequesting,
                action: requestAccess
            ) {
                if status == .notDetermined {
                    Text("В окне iOS выберите «Полный доступ»")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .padding(.top, DS.Spacing.xxs)
                        .transition(.opacity)
                }
            }
            .dsAppear(index: 4)
        }
        .animation(DS.Motion.standard, value: status)
        .task {
            if status.isGranted { await loadThumbnails() }
        }
    }

    // MARK: Hero

    private var hero: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [DS.Swatch.sky.glow.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 150))
                .frame(width: 300, height: 300)

            grid
                .padding(DS.Spacing.s)
                .dsSurface(radius: DS.Radius.xl)
                .onboardingFloat(amplitude: 6, period: 5)
                .onboardingPop(delay: 0.05, from: 0.85)

            badge(text: "Дубликаты", icon: .glyph(.copies), swatch: .lagoon)
                .onboardingFloat(amplitude: 5, period: 4.2, delay: 0.3)
                .offset(x: -112, y: -118)
                .onboardingPop(delay: 0.5)

            badge(text: "Тяжёлые видео", icon: .symbol("play.fill"), swatch: .sunset)
                .onboardingFloat(amplitude: 5, period: 4.6, delay: 0.9)
                .offset(x: 104, y: -8)
                .onboardingPop(delay: 0.75)

            DSGlossyBadge(glyph: .shield, swatch: .sky, size: 58)
                .onboardingFloat(amplitude: 4, period: 3.8, delay: 0.5)
                .offset(x: -104, y: 126)
                .onboardingPop(delay: 1.0)

            if revealsBadges {
                DSGlossyBadge(systemName: "checkmark", swatch: .keep, size: 54)
                    .offset(x: 110, y: 120)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.fixed(Self.cell), spacing: 6), count: 3)
        let swatches: [DS.Swatch] = [.ocean, .sunset, .lagoon, .grape, .sky, .gold, .lagoon, .sunset, .ocean]
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<Self.gridCount, id: \.self) { index in
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                        .fill(swatches[index].gradient)
                        .overlay {
                            DSMountain(peak: CGPoint(x: 0.35, y: 0.55), spread: 0.6)
                                .fill(.white.opacity(0.22))
                        }

                    if index < thumbnails.count {
                        Image(uiImage: thumbnails[index])
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity.combined(with: .scale(scale: 1.15)))
                    }
                }
                .frame(width: Self.cell, height: Self.cell)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            }
        }
        .frame(width: Self.cell * 3 + 12)
        .overlay { ScanBeam(isActive: !revealsBadges) }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
    }

    private func badge(text: String, icon: DSGlossyBadge.Icon, swatch: DS.Swatch) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            DSGlossyBadge(icon: icon, swatch: swatch, size: 26)
            Text(text)
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(DS.Palette.textPrimary)
        }
        .padding(.leading, DS.Spacing.xxs + 2)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xxs + 2)
        .glassEffect(.regular, in: .capsule)
    }

    // MARK: Actions

    private func requestAccess() {
        guard !isRequesting else { return }
        guard status == .notDetermined else {
            onContinue()
            return
        }
        Task {
            isRequesting = true
            status = await PhotoManager.shared.requestAuthorization()
            isRequesting = false
            if status.isGranted {
                await loadThumbnails()
                // Let the real photos land before moving on.
                try? await Task.sleep(for: .seconds(1.3))
            }
            onContinue()
        }
    }

    private func loadThumbnails() async {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = Self.gridCount
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }

        let side = Self.cell * UITraitCollection.current.displayScale
        let size = CGSize(width: side, height: side)
        for asset in assets {
            guard let image = await PhotoManager.shared.requestGridThumbnail(for: asset, targetSize: size) else { continue }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { thumbnails.append(image) }
            try? await Task.sleep(for: .milliseconds(60))
        }
        DSHaptics.shared.play(.save)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { revealsBadges = true }
    }
}

/// Light band that sweeps down the grid while we "look" at the library.
private struct ScanBeam: View {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDown = false

    var body: some View {
        GeometryReader { geo in
            LinearGradient(
                colors: [DS.Swatch.sky.colors[1].opacity(0), DS.Swatch.sky.colors[1].opacity(0.5)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 44)
            .overlay(alignment: .bottom) {
                Capsule().fill(.white).frame(height: 2).shadow(color: DS.Swatch.sky.glow, radius: 6)
            }
            .offset(y: isDown ? geo.size.height : -44)
        }
        .opacity(isActive && !reduceMotion ? 1 : 0)
        .animation(.easeOut(duration: 0.4), value: isActive)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: false)) { isDown = true }
        }
    }
}

#Preview {
    OnboardingPhotosPage {}
        .background(OnboardingBackground(swatch: .sky))
}
