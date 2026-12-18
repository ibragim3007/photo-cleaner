import SwiftUI
import Photos
import UIKit

/// Glass button in the top card's corner: share the photo. Albums are a swipe up away.
struct SwipeCardActions: View {
    let asset: PHAsset
    let preview: UIImage?

    var body: some View {
        ShareLink(
            item: ShareablePhoto(asset: asset),
            preview: SharePreview("Фото", image: Image(uiImage: preview ?? UIImage()))
        ) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: .circle)
                // The whole circle takes the tap, not just the icon's strokes.
                .contentShape(.circle)
        }
        .accessibilityLabel("Поделиться")
        // Dark glass keeps the white icon readable on any photo.
        .environment(\.colorScheme, .dark)
    }
}
