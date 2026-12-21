import Observation
import Photos
import SwiftUI

/// Asks «В какой альбом?» for one photo or video: opens `AlbumPickerSheet` and waits for
/// the answer. A swipe deck holds its card meanwhile (`SwipeConfirmAction`), so the photo
/// flies off only once an album is picked, and settles back if the sheet is closed.
@MainActor
@Observable
final class AlbumPicker {
    struct Request: Identifiable {
        let id = UUID()
        let asset: PHAsset
    }

    /// The sheet is up for this asset.
    var request: Request?

    @ObservationIgnored private var continuation: CheckedContinuation<AlbumChoice?, Never>?
    /// Picks waiting for the screen's swipe handler, by asset ID.
    @ObservationIgnored private var picked: [String: AlbumChoice] = [:]

    /// Opens the sheet; returns the user's pick, or nil once the sheet is closed without one.
    func pick(for asset: PHAsset) async -> AlbumChoice? {
        finish(nil)
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            request = Request(asset: asset)
        }
    }

    func finish(_ choice: AlbumChoice?) {
        if let choice, let request {
            picked[request.asset.localIdentifier] = choice
        }
        request = nil
        continuation?.resume(returning: choice)
        continuation = nil
    }

    /// The pick for this asset, handed over once (the swipe that follows it).
    func takeChoice(for asset: PHAsset) -> AlbumChoice? {
        picked.removeValue(forKey: asset.localIdentifier)
    }

    /// A deck's «В альбом» swipe that asks first.
    func swipeConfirm<Item>(asset: @escaping (Item) -> PHAsset) -> SwipeConfirmAction<Item> {
        SwipeConfirmAction(action: .moments) { [weak self] item in
            await self?.pick(for: asset(item)) != nil
        }
    }
}

extension View {
    /// Presents the album sheet whenever `picker` asks.
    func albumPicker(_ picker: AlbumPicker) -> some View {
        sheet(item: Binding(
            get: { picker.request },
            set: { if $0 == nil { picker.finish(nil) } }
        )) { request in
            AlbumPickerSheet(asset: request.asset) { picker.finish($0) }
        }
    }
}
