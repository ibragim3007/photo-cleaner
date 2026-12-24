import Photos
import SwiftUI

/// Right after the try-out's last card: the photos swiped left, all ticked, and one button.
///
///  Проверьте перед удалением
///  Нажмите на фото, чтобы оставить его
///  ┌───┐┌───┐┌───┐
///  │  ✓││  ✓││   │  ← a tap unticks: the photo fades and stays in the library
///  └───┘└───┘└───┘
///  [ Удалить 2 фото · 8 МБ ]
///
/// With nothing ticked the button turns into «Продолжить», so there's always a way on.
struct OnboardingTourReview: View {
    /// Everything that was marked when the cards ran out: unticked photos keep their place.
    let photos: [PHAsset]
    /// IDs still going to be deleted.
    let selected: Set<String>
    let bytes: Int64
    let isDeleting: Bool
    let onToggle: (PHAsset) -> Void
    let onDelete: () -> Void
    let onContinue: () -> Void

    /// Few photos get bigger tiles.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: photos.count <= 4 ? 2 : 3)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.l) {
                titles
                    .dsAppear(index: 0)

                LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
                    ForEach(Array(photos.enumerated()), id: \.element.localIdentifier) { index, asset in
                        cell(asset)
                            .dsAppear(index: index + 1)
                    }
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.s)
            .padding(.bottom, DS.Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .disabled(isDeleting)
        .dsBottomBar {
            button
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xs)
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text("Check before deleting")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Tap a photo to keep it")
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func cell(_ asset: PHAsset) -> some View {
        let isSelected = selected.contains(asset.localIdentifier)
        return Button { onToggle(asset) } label: {
            OnboardingTourReviewCell(asset: asset, isSelected: isSelected)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .accessibilityLabel("Photo")
        .accessibilityValue(isSelected ? Text("Will be deleted") : Text("Will stay"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var button: some View {
        if selected.isEmpty {
            Button {
                DSHaptics.shared.play(.tap)
                onContinue()
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    Text("Continue")
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle())
        } else {
            Button(action: onDelete) {
                HStack(spacing: DS.Spacing.xs) {
                    if isDeleting {
                        ProgressView().tint(DS.Swatch.delete.onFill)
                    }
                    Text(bytes > 0 ? "Delete \(selected.count) photos · \(DS.Format.bytes(bytes))" : "Delete \(selected.count) photos")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .animation(.snappy, value: selected)
            }
            .buttonStyle(.dsDestructive)
            .disabled(isDeleting)
        }
    }
}

/// Ticked photos stay bright; an unticked one steps back, since it's no longer part of the cleanup.
private struct OnboardingTourReviewCell: View {
    let asset: PHAsset
    let isSelected: Bool

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)

    var body: some View {
        Color.clear
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                VideoThumbnail(asset: asset, pixelSide: 640)
                    .opacity(isSelected ? 1 : 0.4)
            }
            .overlay(alignment: .bottomTrailing) {
                DSSelectionCheck(isOn: isSelected, swatch: .delete, size: 28)
                    .padding(DS.Spacing.xs)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline) }
            .scaleEffect(isSelected ? 1 : 0.95)
            .animation(.spring(response: 0.3, dampingFraction: 0.68), value: isSelected)
            .contentShape(shape)
    }
}
