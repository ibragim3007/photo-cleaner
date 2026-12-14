#if DEBUG
import SwiftUI

/// Living style guide. Open the preview to see every token and component.
struct DSCatalog: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xxl) {
                typography
                colors
                spacing
                components
            }
            .padding(DS.Spacing.screen)
        }
        .dsScreenBackground()
    }

    private var typography: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            DSSectionHeader(title: "Typography")
            Text("Display").dsFont(DS.Typography.display)
            Text("Title").dsFont(DS.Typography.title)
            Text("Card title").dsFont(DS.Typography.cardTitle)
            Text("Headline").dsFont(DS.Typography.headline)
            Text("Body — основной текст").dsFont(DS.Typography.body)
            Text("Callout — поясняющий текст").dsFont(DS.Typography.callout)
            Text("Caption — подписи").dsFont(DS.Typography.caption)
            Text("Overline").dsFont(DS.Typography.overline)
        }
        .foregroundStyle(DS.Palette.textPrimary)
    }

    private var colors: some View {
        let swatches: [(String, Color)] = [
            ("background", DS.Palette.background),
            ("surface", DS.Palette.surface),
            ("surfaceMuted", DS.Palette.surfaceMuted),
            ("textPrimary", DS.Palette.textPrimary),
            ("textSecondary", DS.Palette.textSecondary),
            ("textTertiary", DS.Palette.textTertiary),
            ("accent", DS.Palette.accent),
            ("delete", DS.Palette.Tint.delete),
            ("keep", DS.Palette.Tint.keep),
            ("sun", DS.Palette.Tint.sun),
        ]
        let gradients: [(String, DS.Swatch)] = [
            ("ocean", .ocean), ("sunset", .sunset), ("lagoon", .lagoon), ("sky", .sky), ("grape", .grape),
        ]
        return VStack(alignment: .leading, spacing: DS.Spacing.s) {
            DSSectionHeader(title: "Palette")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.s), count: 5), spacing: DS.Spacing.s) {
                ForEach(swatches, id: \.0) { name, color in
                    VStack(spacing: DS.Spacing.xxs) {
                        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                            .fill(color)
                            .frame(height: 48)
                            .overlay {
                                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                                    .strokeBorder(DS.Palette.hairline)
                            }
                        Text(name)
                            .font(.system(size: 9))
                            .foregroundStyle(DS.Palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
            HStack(spacing: DS.Spacing.s) {
                ForEach(gradients, id: \.0) { name, swatch in
                    Text(name)
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .bottomLeading)
                        .padding(DS.Spacing.xs)
                        .dsGlossy(swatch, radius: DS.Radius.m)
                }
            }
        }
    }

    private var spacing: some View {
        let steps: [(String, CGFloat)] = [
            ("xxs", DS.Spacing.xxs), ("xs", DS.Spacing.xs), ("s", DS.Spacing.s), ("m", DS.Spacing.m),
            ("l", DS.Spacing.l), ("xl", DS.Spacing.xl), ("xxl", DS.Spacing.xxl), ("xxxl", DS.Spacing.xxxl),
        ]
        return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            DSSectionHeader(title: "Spacing", subtitle: "4pt grid")
            ForEach(steps, id: \.0) { name, value in
                HStack(spacing: DS.Spacing.s) {
                    Text("\(name) · \(Int(value))")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(width: 72, alignment: .leading)
                    Capsule()
                        .fill(DS.Swatch.ocean.gradient)
                        .frame(width: value * 3, height: 8)
                }
            }
        }
    }

    private var components: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            DSSectionHeader(title: "Components")

            HStack(spacing: DS.Spacing.s) {
                DSMediaCard(kind: .photo, width: 72)
                DSMediaCard(kind: .video, width: 72)
                DSGlossyBadge(systemName: "xmark", swatch: .delete, size: 36)
                DSGlossyBadge(systemName: "heart.fill", swatch: .keep, size: 36)
                DSGlossyBadge(glyph: .squeeze, swatch: .grape, size: 36)
                DSTag(text: "Скоро")
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity)
            .dsGlossy(.ocean)

            HStack(spacing: DS.Spacing.grid) {
                ModeTile(mode: .swipeVideos) {}
                ModeTile(mode: .compressPhotos) {}
            }
            .frame(height: DS.Size.tile)

            HStack(spacing: DS.Spacing.s) {
                ForEach(DSGlyph.allCases, id: \.self) { glyph in
                    DSGlyphBadge(glyph: glyph, swatch: .grape, size: 36)
                }
            }

            DSKeepOpenNotice(message: "Сжатие идёт, только пока приложение открыто. Экран не погаснет сам", swatch: .grape)

            CatalogControls()

            Button("Primary") {}.buttonStyle(.dsPrimary)
            Button("Secondary") {}.buttonStyle(.dsSecondary)
            Button("Disabled") {}.buttonStyle(.dsPrimary).disabled(true)

            DSEmptyState(
                systemName: "checkmark",
                tint: DS.Palette.Tint.keep,
                title: "Готово",
                message: "Пример пустого состояния"
            )
            .padding(.vertical, DS.Spacing.l)
            .dsSurface()
        }
    }
}

/// Interactive controls need their own state.
private struct CatalogControls: View {
    @State private var value = 0.5
    @State private var option = 0
    @State private var isOn = true
    @State private var viewMode = DSViewMode.grid

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            DSSegmentedPicker(selection: $option, options: [0, 1], swatch: .grape) { index, _ in
                Text(index == 0 ? "Без потерь" : "Компактно").dsFont(DS.Typography.button)
            }
            DSViewModeToggle(mode: $viewMode, swatch: .amber)
                .glassEffect(.regular, in: .capsule)
            DSSlider(value: $value, swatch: .grape, marks: [0, 0.25, 0.5, 0.75, 1])
            HStack(spacing: DS.Spacing.l) {
                DSProgressRing(progress: value, swatch: .grape, lineWidth: 10) {
                    Text("\(Int(value * 100))%").dsFont(DS.Typography.headline)
                }
                .frame(width: 96, height: 96)
                DSSelectionCheck(isOn: isOn, swatch: .grape, size: 32)
                    .onTapGesture { isOn.toggle() }
                DSToggle(isOn: $isOn, swatch: .sky)
            }
            HStack(spacing: DS.Spacing.m) {
                DSMiniRing(progress: value, swatch: .ocean).frame(width: 28, height: 28)
                DSMiniRing(progress: value * 0.6, swatch: .sunset).frame(width: 28, height: 28)
                DSMiniRing(progress: 1).frame(width: 28, height: 28)
                DSPageDots(count: 4, index: Int(value * 3.99), tint: DS.Palette.Tint.lagoon)
            }
        }
    }
}

#Preview("DS Catalog — Light") { DSCatalog() }
#Preview("DS Catalog — Dark") { DSCatalog().preferredColorScheme(.dark) }
#endif
