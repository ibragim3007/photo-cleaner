import SwiftUI

/// Main menu: a bento grid of cleaning modes.
struct HomeView: View {
    let onSelect: (AppMode) -> Void

    @State private var storage: DeviceStorage?
    @Environment(\.scenePhase) private var scenePhase
    private let advisor = HomeAdvisor.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                header
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.l) {
                    recommendation
                    grid
                }
                .animation(DS.Motion.standard, value: advisor.recommendation)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.xs)
            .padding(.bottom, DS.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .dsScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .task { storage = DeviceStorage.current() }
        .onAppear { advisor.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { advisor.refresh() }
        }
    }

    // MARK: Recommendation

    @ViewBuilder
    private var recommendation: some View {
        if let next = advisor.recommendation {
            RecommendationCard(recommendation: next, lowStorage: advisor.lowStorage) {
                onSelect(next.mode)
            }
            .id(next.id)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
                removal: .opacity
            ))
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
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

                Spacer(minLength: DS.Spacing.xs)

                if let storage {
                    StorageChip(storage: storage)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .animation(DS.Motion.standard, value: storage)

            Text("Что чистим?")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: Bento grid
    //
    //  ┌────────┬────────┐
    //  │        │ video  │
    //  │  hero  ├────────┤
    //  │        │similar │
    //  ├────────┴────────┤
    //  │      junk       │
    //  ├────────┬────────┤
    //  │ photo↓ │ video↓ │
    //  └────────┴────────┘

    private var grid: some View {
        let tile = DS.Size.tile
        let gap = DS.Spacing.grid

        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                tileView(.swipePhotos, style: .hero, index: 1)
                    .frame(height: tile * 2 + gap)

                VStack(spacing: gap) {
                    tileView(.swipeVideos, index: 2)
                        .frame(height: tile)
                    tileView(.similarPhotos, index: 3)
                        .frame(height: tile)
                }
            }

            tileView(.junkPhotos, index: 4)
                .frame(height: tile)

            HStack(spacing: gap) {
                tileView(.compressPhotos, index: 5)
                tileView(.compressVideos, index: 6)
            }
            .frame(height: tile)
        }
    }

    private func tileView(_ mode: AppMode, style: ModeTile.Style = .regular, index: Int) -> some View {
        ModeTile(mode: mode, style: style) { onSelect(mode) }
            .dsAppear(index: index)
    }
}

#Preview("Home — Light") {
    NavigationStack { HomeView { _ in } }
}

#Preview("Home — Dark") {
    NavigationStack { HomeView { _ in } }
        .preferredColorScheme(.dark)
}
