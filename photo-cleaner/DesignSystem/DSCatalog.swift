#if DEBUG
import SwiftUI

/// Living style guide. Open the preview to see every token and component in both themes.
struct DSCatalog: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xxl) {
                typography
                palette
                swatches
                spacing
                buttons
                components
            }
            .padding(DS.Spacing.screen)
        }
        .dsScreenBackground()
    }

    // MARK: Typography

    private var typography: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            DSSectionHeader(title: "Typography")
            Text("Display").dsFont(DS.Typography.display)
            Text("Title").dsFont(DS.Typography.title)
            Text("Card title").dsFont(DS.Typography.cardTitle)
            Text("Headline").dsFont(DS.Typography.headline)
            Text(verbatim: "Body — main text").dsFont(DS.Typography.body)
            Text(verbatim: "Callout — supporting text").dsFont(DS.Typography.callout)
            Text(verbatim: "Caption — captions").dsFont(DS.Typography.caption)
            Text("Overline").dsFont(DS.Typography.overline)
            Text(verbatim: "1.2 GB").dsFont(DS.Typography.number)
        }
        .foregroundStyle(DS.Palette.textPrimary)
    }

    // MARK: Palette

    private var palette: some View {
        let groups: [(String, [(String, Color)])] = [
            ("Grounds", [
                ("background", DS.Palette.background),
                ("surface", DS.Palette.surface),
                ("surfaceMuted", DS.Palette.surfaceMuted),
                ("surfacePressed", DS.Palette.surfacePressed),
            ]),
            ("Text", [
                ("textPrimary", DS.Palette.textPrimary),
                ("textSecondary", DS.Palette.textSecondary),
                ("textTertiary", DS.Palette.textTertiary),
                ("textOnColor", DS.Palette.textOnColor),
            ]),
            ("Lines", [
                ("hairline", DS.Palette.hairline),
                ("stroke", DS.Palette.stroke),
                ("scrim", DS.Palette.scrim),
            ]),
            ("Brand", [
                ("accent", DS.Palette.accent),
                ("accentInk", DS.Palette.accentInk),
                ("accentSoft", DS.Palette.accentSoft),
                ("onAccent", DS.Palette.onAccent),
            ]),
        ]
        return VStack(alignment: .leading, spacing: DS.Spacing.m) {
            DSSectionHeader(title: "Palette")
            ForEach(groups, id: \.0) { group, colors in
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(group)
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Palette.textSecondary)
                    HStack(spacing: DS.Spacing.s) {
                        ForEach(colors, id: \.0) { name, color in
                            CatalogChip(name: name, color: color)
                        }
                    }
                }
            }

            // Text on every ground.
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                ForEach([("background", DS.Palette.background), ("surface", DS.Palette.surface), ("surfaceMuted", DS.Palette.surfaceMuted)], id: \.0) { name, ground in
                    HStack(spacing: DS.Spacing.s) {
                        Text(name).foregroundStyle(DS.Palette.textPrimary)
                        Text("secondary").foregroundStyle(DS.Palette.textSecondary)
                        Text("tertiary").foregroundStyle(DS.Palette.textTertiary)
                        Text("accent").foregroundStyle(DS.Palette.accentInk)
                    }
                    .dsFont(DS.Typography.callout)
                    .padding(DS.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dsSurface(radius: DS.Radius.m, fill: ground)
                }
            }
        }
    }

    // MARK: Swatches

    private var swatches: some View {
        let all: [DS.Swatch] = [.ocean, .sky, .grape, .sunset, .lagoon, .amber, .delete, .keep, .gold, .vault, .neutral]
        return VStack(alignment: .leading, spacing: DS.Spacing.s) {
            DSSectionHeader(title: "Swatches", subtitle: "fill + onFill · ink on surface · ink on soft")
            ForEach(all, id: \.self) { swatch in
                HStack(spacing: DS.Spacing.s) {
                    Text(swatch.name)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(swatch.onFill)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(swatch.fill, in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))

                    Text("ink")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(swatch.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .dsSurface(radius: DS.Radius.m)

                    HStack(spacing: DS.Spacing.xxs) {
                        Image(systemName: "star.fill")
                        Text("soft")
                    }
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(swatch.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(swatch.soft, in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                }
            }
        }
    }

    // MARK: Spacing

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
                        .fill(DS.Palette.accent)
                        .frame(width: value * 3, height: 8)
                }
            }
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        VStack(spacing: DS.Spacing.s) {
            DSSectionHeader(title: "Buttons")
            Button("Primary") {}.buttonStyle(.dsPrimary)
            Button("Destructive") {}.buttonStyle(.dsDestructive)
            Button("Gold") {}.buttonStyle(DSPrimaryButtonStyle(swatch: .gold))
            Button("Secondary") {}.buttonStyle(.dsSecondary)
            Button("Plain") {}.buttonStyle(.dsPlain)
            Button("Disabled") {}.buttonStyle(.dsPrimary).disabled(true)
        }
    }

    // MARK: Components

    private var components: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            DSSectionHeader(title: "Components")

            HStack(spacing: DS.Spacing.s) {
                DSMediaCard(kind: .photo, width: 72)
                DSMediaCard(kind: .video, width: 72)
                DSGlossyBadge(systemName: "xmark", swatch: .delete, size: 36)
                DSGlossyBadge(systemName: "heart.fill", swatch: .keep, size: 36)
                DSGlossyBadge(glyph: .squeeze, swatch: .grape, size: 36)
                DSSparkles(size: 16)
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity)
            .dsTile(.ocean)

            HStack(spacing: DS.Spacing.grid) {
                ModeTile(mode: .swipeVideos) {}
                ModeTile(mode: .compressPhotos) {}
            }

            HStack(spacing: DS.Spacing.s) {
                DSIconBadge(systemName: "photo", tint: DS.Palette.accentInk)
                DSIconBadge(systemName: "trash", tint: DS.Swatch.delete.ink)
                DSGlossyBadge(systemName: "heart.fill", swatch: .keep, style: .light, size: DS.Size.iconBadge)
                DSTag(text: "Soon")
                DSTag(text: "New", tint: DS.Palette.accentInk)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 8), spacing: DS.Spacing.xs) {
                ForEach(DSGlyph.allCases, id: \.self) { glyph in
                    DSGlyphBadge(glyph: glyph, swatch: .grape, size: 36)
                }
            }

            DSKeepOpenNotice(message: "Compression only runs while the app is open", swatch: .grape)

            CatalogControls()
                .padding(DS.Spacing.m)
                .dsSurface()

            CatalogPie()
                .padding(DS.Spacing.m)
                .dsSurface()

            DSEmptyState(
                systemName: "checkmark",
                tint: DS.Palette.Tint.keep,
                title: "Done",
                message: "Empty state example"
            )
            .padding(.vertical, DS.Spacing.l)
            .dsSurface()
        }
    }
}

/// A named color chip with a hairline, so light colors stay visible on the ground.
private struct CatalogChip: View {
    let name: String
    let color: Color

    var body: some View {
        VStack(spacing: DS.Spacing.xxs) {
            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                .fill(color)
                .frame(height: 44)
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                        .strokeBorder(DS.Palette.hairline)
                }
            Text(name)
                .font(.system(size: 9))
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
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
            DSSegmentedPicker(selection: $option, options: [0, 1]) { index, _ in
                Text(verbatim: index == 0 ? "Lossless" : "Compact").dsFont(DS.Typography.button)
            }
            DSViewModeToggle(mode: $viewMode)
                .background(Capsule().fill(DS.Palette.surfaceMuted))
            DSSlider(value: $value, marks: [0, 0.25, 0.5, 0.75, 1])
            HStack(spacing: DS.Spacing.l) {
                DSProgressRing(progress: value, lineWidth: 10) {
                    Text("\(Int(value * 100))%").dsFont(DS.Typography.headline)
                }
                .frame(width: 96, height: 96)
                DSSelectionCheck(isOn: isOn, size: 32)
                    .onTapGesture { isOn.toggle() }
                DSToggle(isOn: $isOn)
                DSToggle(isOn: .constant(false))
            }
            DSFlowLayout {
                DSChip(title: "Chip", isOn: isOn) { isOn.toggle() }
                DSChip(title: "Another chip", isOn: !isOn) { isOn.toggle() }
            }
            HStack(spacing: DS.Spacing.m) {
                DSMiniRing(progress: value).frame(width: 28, height: 28)
                DSMiniRing(progress: value * 0.6, swatch: .sunset).frame(width: 28, height: 28)
                DSMiniRing(progress: 1).frame(width: 28, height: 28)
                DSPageDots(count: 4, index: Int(value * 3.99))
            }
        }
    }
}

private struct CatalogPie: View {
    @State private var selection: String?

    var body: some View {
        DSPie3D(
            slices: [
                .init(id: "photos", value: 46, color: DS.Swatch.ocean.fill, label: "58%"),
                .init(id: "videos", value: 22, color: DS.Swatch.sky.fill, label: "28%"),
                .init(id: "live", value: 8, color: DS.Swatch.lagoon.fill),
                .init(id: "screens", value: 3, color: DS.Swatch.amber.fill),
            ],
            selection: $selection
        )
        .frame(height: 180)
    }
}

#Preview("DS Catalog — Light") { DSCatalog() }
#Preview("DS Catalog — Dark") { DSCatalog().preferredColorScheme(.dark) }
#endif
