import SwiftUI

/// Main menu: a bento grid of cleaning modes.
struct HomeView: View {
    let onSelect: (AppMode) -> Void

    @State private var storage: DeviceStorage?
    @State private var showsSettings = false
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
                .animation(DS.Motion.standard, value: advisor.isVisible)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.xs)
            .padding(.bottom, DS.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .dsScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showsSettings) { SettingsScreen() }
        .task { storage = DeviceStorage.current() }
        .onAppear { advisor.refresh() }
        // Leaving for a mode ends a pending «Вернуть»: it shouldn't greet you on the way back.
        .onDisappear { advisor.settleSkip() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { advisor.refresh() }
        }
        // Back from settings (maybe after a cleanup elsewhere) — fresh numbers in the chip.
        .onChange(of: showsSettings) { _, shows in
            if !shows { storage = DeviceStorage.current() }
        }
    }

    // MARK: Recommendation

    @ViewBuilder
    private var recommendation: some View {
        if advisor.isVisible {
            RecommendationDeck(advisor: advisor, onOpen: open)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
                    removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                ))
        }
    }

    /// Opening a mode — from the card or a tile — tells the advisor it was used.
    private func open(_ mode: AppMode) {
        advisor.didOpen(mode)
        onSelect(mode)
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
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(-1)

                Spacer(minLength: DS.Spacing.xs)

                headerControls
            }
            .animation(DS.Motion.standard, value: storage)

            Text("Что чистим?")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// Storage chip and the settings button, side by side in one glass group.
    /// Both lead to settings: that's where the space breakdown lives.
    private var headerControls: some View {
        GlassEffectContainer(spacing: DS.Spacing.xs) {
            HStack(spacing: 6) {
                if let storage {
                    Button(action: openSettings) {
                        StorageChip(storage: storage)
                            // Stays on one line; the title gives way first.
                            .fixedSize()
                    }
                    .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
                    .accessibilityHint("Открывает подробности о памяти")
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }

                Button(action: openSettings) {
                    DSGlyphView(glyph: .gear, size: 19, weight: 0.09, color: DS.Palette.textPrimary)
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular.interactive(), in: .circle)
                        // The whole circle takes the tap, not just the icon's strokes.
                        .contentShape(.circle)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
                .accessibilityLabel("Настройки")
            }
        }
    }

    private func openSettings() {
        DSHaptics.shared.play(.tap)
        showsSettings = true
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
        ModeTile(mode: mode, style: style) { open(mode) }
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
