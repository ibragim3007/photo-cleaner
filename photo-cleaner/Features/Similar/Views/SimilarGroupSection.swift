import Photos
import SwiftUI

/// One group: header with a select toggle, then a horizontal strip of cards,
/// the best photo first.
struct SimilarGroupSection: View {
    let group: SimilarGroup
    let selection: Set<String>
    let onToggle: (SimilarPhoto) -> Void
    let onToggleGroup: () -> Void
    let onKeepAll: () -> Void
    let onMakeBest: (SimilarPhoto) -> Void

    private var isGroupSelected: Bool {
        group.photos.contains { selection.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            header
                .padding(.horizontal, DS.Spacing.screen)

            ScrollView(.horizontal) {
                LazyHStack(spacing: DS.Spacing.xs) {
                    ForEach(group.photos) { photo in
                        card(photo)
                            .containerRelativeFrame(.horizontal, count: 7, span: 3, spacing: DS.Spacing.xs)
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, DS.Spacing.xs)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, DS.Spacing.screen, for: .scrollContent)
        }
    }

    // MARK: Header

    private var title: String {
        let count = group.photos.count
        switch group.kind {
        case .duplicate: return "\(count) \(DS.Format.plural(count, "копия", "копии", "копий"))"
        case .similar: return "\(count) похожих"
        }
    }

    /// Sizes are on every card, so the date is enough here.
    private var subtitle: String {
        group.date.map(DS.Format.date) ?? "Без даты"
    }

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(subtitle)
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: DS.Spacing.xs)

            HStack(spacing: DS.Spacing.xs) {
                GroupHeaderButton(title: "Оставить все", systemImage: "checkmark", tint: DS.Palette.Tint.keep, action: onKeepAll)
                    .accessibilityHint("Ничего из группы не будет удалено")
                GroupHeaderButton(
                    title: isGroupSelected ? "Снять" : "Выбрать",
                    tint: isGroupSelected ? DS.Palette.textSecondary : DS.Palette.Tint.lagoon,
                    action: onToggleGroup
                )
                .animation(DS.Motion.standard, value: isGroupSelected)
            }
            .fixedSize()
        }
    }

    // MARK: Card

    private func card(_ photo: SimilarPhoto) -> some View {
        let isSelected = selection.contains(photo.id)
        let isBest = photo.id == group.bestID

        return Button { onToggle(photo) } label: {
            SimilarPhotoCard(
                photo: photo,
                isSelected: isSelected,
                best: isBest ? group.reason : nil
            )
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .accessibilityLabel(accessibilityLabel(photo, isBest: isBest))
        .accessibilityValue(isSelected ? "Будет удалено" : "Останется")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            if !isBest {
                Button("Сделать лучшим", systemImage: "star") { onMakeBest(photo) }
            }
            Button(isSelected ? "Не удалять" : "Удалить", systemImage: isSelected ? "arrow.uturn.backward" : "trash",
                   role: isSelected ? nil : .destructive) { onToggle(photo) }
            Button("Оставить всю группу", systemImage: "checkmark.circle") { onKeepAll() }
        } preview: {
            SimilarPhotoPreview(photo: photo)
        }
    }

    private func accessibilityLabel(_ photo: SimilarPhoto, isBest: Bool) -> String {
        var parts = [isBest ? "Лучшее фото, \(group.reason.title.lowercased())" : "Фото"]
        parts.append(DS.Format.bytes(photo.bytes))
        parts.append(DS.Format.megapixels(photo.megapixels))
        return parts.joined(separator: ", ")
    }
}

// MARK: - Card

/// Thumbnail with size, a «Лучшее» badge on the keeper and a red delete mark.
struct SimilarPhotoCard: View {
    let photo: SimilarPhoto
    let isSelected: Bool
    /// Set on the photo the app suggests keeping.
    let best: BestReason?

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)

    var body: some View {
        Color.clear
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay { VideoThumbnail(asset: photo.asset, pixelSide: 560) }
            .overlay {
                // Selected photos dim and blush red, so the keeper visibly stands out.
                ZStack {
                    Color.black.opacity(isSelected ? 0.18 : 0)
                    DS.Swatch.delete.gradient.opacity(isSelected ? 0.16 : 0)
                }
            }
            .overlay(alignment: .topLeading) {
                if let best { BestBadge(reason: best).padding(DS.Spacing.xs) }
            }
            .overlay(alignment: .bottomLeading) { sizeChip }
            .overlay(alignment: .bottomTrailing) {
                DSSelectionCheck(isOn: isSelected, swatch: .delete, size: 28)
                    .padding(DS.Spacing.xs)
            }
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(DS.Swatch.delete.gradient, lineWidth: 3)
                    .opacity(isSelected ? 1 : 0)
            }
            .overlay {
                shape
                    .strokeBorder(DS.Swatch.keep.gradient, lineWidth: 3)
                    .opacity(best != nil && !isSelected ? 1 : 0)
            }
            .shadow(
                color: (isSelected ? DS.Swatch.delete.glow : DS.Swatch.keep.glow).opacity(isSelected || best != nil ? 0.28 : 0),
                radius: 10, y: 5
            )
            .scaleEffect(isSelected ? 0.95 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.68), value: isSelected)
            .contentShape(shape)
    }

    private var sizeChip: some View {
        Text(DS.Format.bytes(photo.bytes))
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Capsule().fill(.black.opacity(0.35)))
            .background(.ultraThinMaterial, in: Capsule())
            .padding(DS.Spacing.xs)
    }
}

/// Dark glass capsule on the keeper: sparkle, «Лучшее» and the reason it won.
struct BestBadge: View {
    let reason: BestReason

    var body: some View {
        HStack(spacing: 6) {
            DSGlyphView(glyph: .sparkle, size: 16, weight: 0.12, style: DS.Swatch.keep.gradient)
            VStack(alignment: .leading, spacing: 0) {
                Text("Лучшее")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text(reason.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        // Same dark scrim as the size chip: readable on any photo, in both themes.
        .background(Capsule().fill(.black.opacity(0.38)))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
        .transition(.scale(scale: 0.7).combined(with: .opacity))
    }
}

/// Small capsule button in a group header.
struct GroupHeaderButton: View {
    let title: String
    var systemImage: String? = nil
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 10, weight: .black, design: .rounded))
                }
                Text(title)
                    .contentTransition(.interpolate)
            }
            .dsFont(DS.Typography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(tint)
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .background(Capsule().fill(tint.opacity(0.12)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
    }
}

/// Large preview for the long-press menu, in the photo's own proportions.
struct SimilarPhotoPreview: View {
    let photo: SimilarPhoto

    var body: some View {
        let width = Double(max(1, photo.asset.pixelWidth))
        let height = Double(max(1, photo.asset.pixelHeight))
        let size = width >= height
            ? CGSize(width: 360, height: 360 * height / width)
            : CGSize(width: 360 * width / height, height: 360)
        VideoThumbnail(asset: photo.asset, pixelSide: 1100)
            .frame(width: size.width, height: size.height)
    }
}
