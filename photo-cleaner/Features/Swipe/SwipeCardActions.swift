import SwiftUI
import Photos
import UIKit

/// «Поделиться» row of the «…» menu: shares the original asset.
/// The rendered card is only the share sheet preview.
struct SwipeCardActions: View {
    let asset: PHAsset
    let preview: UIImage?

    var body: some View {
        ShareLink(
            item: ShareablePhoto(asset: asset),
            preview: SharePreview("Фото", image: Image(uiImage: preview ?? UIImage()))
        ) {
            DSMenuLabel(title: "Поделиться", glyph: .share)
        }
    }
}

/// Fixed footprint so even a long queue never moves the decision buttons.
struct SwipeTrashButton: View {
    let count: Int
    let size: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "trash")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)
                .symbolEffect(.bounce, value: count)
                .frame(width: 44, height: 44)
                .background(Circle().fill(DS.Palette.surface))
                .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : String(count))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textOnColor)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(DS.Palette.Tint.delete))
                            .offset(x: 3, y: -9)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .disabled(count == 0)
        .opacity(count == 0 ? DS.Opacity.disabled : 1)
        .accessibilityLabel("Корзина")
        .accessibilityValue(count == 0 ? "Пусто" : "К удалению \(count) фото, \(size)")
    }
}
