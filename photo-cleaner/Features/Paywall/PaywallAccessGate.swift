import Photos
import SwiftUI

/// What the paywall shows instead of the plans while the app can't see the whole gallery:
/// no access yet, access refused, or only some photos picked. Premium cleans the whole
/// library, so there's nothing to sell until full access is on.
struct PaywallAccessGate: View {
    let status: PhotoAuthorizationState
    /// «Разрешить доступ» (the iOS prompt) or «Открыть Настройки».
    let onOpenAccess: () -> Void

    /// Photos the app can see with limited access; nil until counted.
    @State private var visibleCount: Int?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: DS.Spacing.xl) {
                    LockedGalleryHero(status: status, visibleCount: visibleCount ?? 0)
                        .dsAppear(index: 0)

                    VStack(spacing: DS.Spacing.xs) {
                        Text("Full access to your library is\u{00A0}needed")
                            .dsFont(DS.Typography.title)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(subtitle)
                            .dsFont(DS.Typography.callout)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .contentTransition(.opacity)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .dsAppear(index: 1)

                    if opensSettings {
                        PhotoAccessSettingsGuide(buttonTitle: buttonTitle)
                            .dsAppear(index: 2)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xxxl + DS.Spacing.s)
                .padding(.bottom, DS.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            footer
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
                .dsAppear(index: 3)
        }
        .animation(DS.Motion.standard, value: status)
        .animation(DS.Motion.standard, value: visibleCount)
        .task(id: status) { visibleCount = status == .limited ? Self.countVisible() : nil }
    }

    /// The iOS prompt only shows once; after that the way to full access is Settings.
    private var opensSettings: Bool { status != .notDetermined }

    private var buttonTitle: String { opensSettings ? String(localized: "Open Settings") : String(localized: "Allow Access") }

    private var subtitle: String {
        switch status {
        case .limited:
            let count = visibleCount ?? 0
            let seen = count == 0
                ? String(localized: "No photos are selected right now.")
                : String(localized: "Only \(count) photos are shared right now.")
            return seen + " " + String(localized: "Premium looks for duplicates, large videos and\u{00A0}junk across your whole library. Without full access, it can\u{00A0}not\u{00A0}see them")
        case .denied, .restricted:
            return String(localized: "Photo access is off, so Premium has nothing to clean. Turn it on, it only takes three taps")
        case .notDetermined, .authorized:
            return String(localized: "Premium looks for duplicates, large videos and\u{00A0}junk across your whole library. In\u{00A0}the iOS prompt, choose “Allow Full Access”")
        }
    }

    private var footer: some View {
        VStack(spacing: DS.Spacing.s) {
            Button(action: onOpenAccess) {
                Text(buttonTitle)
                    .contentTransition(.opacity)
            }
            .buttonStyle(.dsPrimary)

            HStack(spacing: DS.Spacing.xxs + 2) {
                DSGlyphView(glyph: .shield, size: 13, color: DS.Palette.textSecondary)
                    .frame(width: 14, height: 14)
                Text("Your photos never leave your iPhone")
            }
            .dsFont(DS.Typography.caption)
            .foregroundStyle(DS.Palette.textSecondary)
            .padding(.vertical, DS.Spacing.xxs)
            .accessibilityElement(children: .combine)
        }
    }

    private static func countVisible() -> Int {
        PHAsset.fetchAssets(with: PHFetchOptions()).count
    }
}

// MARK: - Hero

/// A 3×3 gallery: the photos the app can see are open, the rest sit behind a lock.
/// With limited access the open ones are the user's own picks.
private struct LockedGalleryHero: View {
    let status: PhotoAuthorizationState
    let visibleCount: Int

    @State private var thumbnails: [UIImage] = []

    private static let columns = 3
    private static let tileCount = 9
    private static let cell: CGFloat = 64
    private static let gap: CGFloat = 6

    /// Never all nine: even a big pick is a part, and the grid should read that way.
    private var openCount: Int {
        status == .limited ? min(visibleCount, Self.tileCount - 4) : 0
    }

    var body: some View {
        VStack(spacing: 0) {
            grid
                .padding(DS.Spacing.s)
                .dsSurface(radius: DS.Radius.xl)

            chip
                .offset(y: -DS.Spacing.m)
                .padding(.bottom, -DS.Spacing.m)
        }
        .accessibilityHidden(true)
        .task(id: openCount) { await loadThumbnails() }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.fixed(Self.cell), spacing: Self.gap), count: Self.columns)
        return LazyVGrid(columns: columns, spacing: Self.gap) {
            ForEach(0..<Self.tileCount, id: \.self) { index in
                Group {
                    if index < openCount {
                        openTile(index)
                    } else {
                        lockedTile
                    }
                }
                .frame(width: Self.cell, height: Self.cell)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            }
        }
        .frame(width: Self.cell * CGFloat(Self.columns) + Self.gap * CGFloat(Self.columns - 1))
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: openCount)
    }

    private func openTile(_ index: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(DS.Palette.accentSoft)
                .overlay {
                    DSMountain(peak: CGPoint(x: 0.35, y: 0.55), spread: 0.6)
                        .fill(DS.Palette.accentSoft)
                }
            if index < thumbnails.count {
                Image(uiImage: thumbnails[index])
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
    }

    private var lockedTile: some View {
        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
            .fill(DS.Palette.surfaceMuted)
            .overlay {
                Image(systemName: "lock.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
    }

    /// «Открыто 3 фото» / «Доступ закрыт» — the grid's one-line caption, over its bottom edge.
    private var chip: some View {
        HStack(spacing: DS.Spacing.xs) {
            OnboardingIconBadge(icon: .symbol("lock.fill"), swatch: .amber, filled: true, size: 24)
            Text(chipText)
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.opacity)
        }
        .padding(.leading, DS.Spacing.xxs + 2)
        .padding(.trailing, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xxs + 2)
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }

    private var chipText: String {
        switch status {
        case .limited:
            visibleCount == 0
                ? String(localized: "No photos selected")
                : String(localized: "\(visibleCount ?? 0) photos shared")
        case .denied, .restricted:
            String(localized: "Access is off")
        case .notDetermined, .authorized:
            String(localized: "No library access yet")
        }
    }

    private func loadThumbnails() async {
        guard openCount > 0, thumbnails.count < openCount else { return }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = openCount
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }

        let side = Self.cell * UITraitCollection.current.displayScale
        let size = CGSize(width: side, height: side)
        var loaded: [UIImage] = []
        for asset in assets {
            guard let image = await PhotoManager.shared.requestGridThumbnail(for: asset, targetSize: size) else { continue }
            loaded.append(image)
        }
        withAnimation(.easeOut(duration: 0.3)) { thumbnails = loaded }
    }
}

#Preview("Частичный доступ") {
    PaywallAccessGate(status: .limited) {}
        .background(DS.Palette.background)
}

#Preview("Доступ закрыт · тёмная") {
    PaywallAccessGate(status: .denied) {}
        .background(DS.Palette.background)
        .preferredColorScheme(.dark)
}

#Preview("Ещё не спрашивали") {
    PaywallAccessGate(status: .notDetermined) {}
        .background(DS.Palette.background)
}
