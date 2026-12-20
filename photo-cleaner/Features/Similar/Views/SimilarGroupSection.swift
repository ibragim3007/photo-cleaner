import Photos
import SwiftUI

/// One group: header with keep / delete actions, then a horizontal strip of
/// cards, the best photo first. Each group can be finished on its own.
struct SimilarGroupSection: View {
    let group: SimilarGroup
    let selection: Set<String>
    let isReviewed: Bool
    /// This group's photos are being deleted.
    let isDeleting: Bool
    let onToggle: (SimilarPhoto) -> Void
    let onSelectSuggested: () -> Void
    let onKeepAll: () -> Void
    let onMakeBest: (SimilarPhoto) -> Void
    let onDelete: () -> Void

    private var selectedCount: Int {
        group.photos.filter { selection.contains($0.id) }.count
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
        case .duplicate: return String(localized: "\(count) copies")
        case .similar: return String(localized: "\(count) similar")
        }
    }

    /// Sizes are on every card, so the date is enough here.
    private var subtitle: String {
        group.date.map(DS.Format.date) ?? String(localized: "No date")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .lineLimit(1)
                        .fixedSize()
                    if isReviewed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(DS.Swatch.keep.ink)
                            .transition(.scale.combined(with: .opacity))
                            .accessibilityLabel("Reviewed")
                    }
                }
                Text(subtitle)
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.opacity)
            }
            .animation(DS.Motion.standard, value: isReviewed)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: DS.Spacing.xs)

            HStack(spacing: DS.Spacing.xs) {
                GroupHeaderButton(title: String(localized: "Keep All"), systemImage: "checkmark", swatch: .keep, action: onKeepAll)
                    .accessibilityHint("Nothing in this group will be deleted, and the group leaves the list")

                if selectedCount > 0 {
                    GroupHeaderButton(
                        title: String(localized: "Delete \(selectedCount)"),
                        systemImage: ProGate.isOpen ? "trash.fill" : "lock.fill",
                        swatch: .delete,
                        isLoading: isDeleting,
                        action: onDelete
                    )
                    .accessibilityHint("Deletes the marked photos, the rest of the group stays")
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                } else {
                    GroupHeaderButton(title: String(localized: "Select"), swatch: .ocean, action: onSelectSuggested)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .fixedSize()
            .disabled(isDeleting)
            .animation(DS.Motion.standard, value: selectedCount > 0)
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
        .accessibilityValue(isSelected ? Text("Will be deleted") : Text("Will stay"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            if !isBest {
                Button("Make Best", systemImage: "star") { onMakeBest(photo) }
            }
            Button(isSelected ? "Don't Delete" : "Delete", systemImage: isSelected ? "arrow.uturn.backward" : "trash",
                   role: isSelected ? nil : .destructive) { onToggle(photo) }
            Button("Keep Whole Group", systemImage: "checkmark.circle") { onKeepAll() }
        } preview: {
            SimilarPhotoPreview(photo: photo)
        }
    }

    private func accessibilityLabel(_ photo: SimilarPhoto, isBest: Bool) -> String {
        var parts = [isBest ? String(localized: "Best photo, \(group.reason.title.lowercased())") : String(localized: "Photo")]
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
                // Selected photos dim, so the keeper visibly stands out.
                DS.Palette.scrim.opacity(isSelected ? 0.5 : 0)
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
                    .strokeBorder(DS.Swatch.delete.fill, lineWidth: 3)
                    .opacity(isSelected ? 1 : 0)
            }
            .overlay {
                shape
                    .strokeBorder(DS.Swatch.keep.fill, lineWidth: 3)
                    .opacity(best != nil && !isSelected ? 1 : 0)
            }
            .scaleEffect(isSelected ? 0.95 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.68), value: isSelected)
            .contentShape(shape)
    }

    private var sizeChip: some View {
        Text(DS.Format.bytes(photo.bytes))
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(DS.Palette.textOnColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Capsule().fill(DS.Palette.scrim))
            .padding(DS.Spacing.xs)
    }
}

/// Flat scrim capsule on the keeper: sparkle, «Лучшее» and the reason it won.
struct BestBadge: View {
    let reason: BestReason

    var body: some View {
        HStack(spacing: 6) {
            DSGlyphView(glyph: .sparkle, size: 16, weight: 0.12, color: DS.Swatch.keep.fill)
            VStack(alignment: .leading, spacing: 0) {
                Text("Best")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.Palette.textOnColor)
                Text(reason.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textOnColor.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        // Same dark scrim as the size chip: readable on any photo, in both themes.
        .background(Capsule().fill(DS.Palette.scrim))
        .transition(.scale(scale: 0.7).combined(with: .opacity))
    }
}

/// Small capsule button in a group header.
struct GroupHeaderButton: View {
    let title: String
    var systemImage: String? = nil
    let swatch: DS.Swatch
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(swatch.ink)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 10, weight: .black, design: .rounded))
                }
                Text(title)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .dsFont(DS.Typography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(swatch.ink)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, DS.Spacing.xs)
            .background(Capsule().fill(swatch.soft))
            .animation(.snappy, value: title)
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
