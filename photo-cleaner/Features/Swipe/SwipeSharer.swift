import Photos
import UIKit

/// «Поделиться» everywhere in the library (swipe, «…» menu, albums): loads the photo or video, opens the system share sheet and waits.
/// The deck holds the card meanwhile (`SwipeConfirmAction`): once it's sent the card flies
/// off and the photo is kept; closed without sending, the card settles back on top.
///
/// The sheet gets a finished file, not a `ShareLink` that renders on demand: Telegram's
/// extension hung waiting for that data. The copy handed to the sheet outlives it: messengers (WhatsApp, Telegram) read the file
/// from their own extension, sometimes after the sheet has already reported back. It's
/// cleared when the next share starts and at launch.
@MainActor
final class SwipeSharer {
    private var isBusy = false

    /// True once the share sheet sent the asset somewhere.
    @discardableResult
    func share(_ asset: PHAsset) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }

        Self.clearLeftovers()
        guard let url = try? await Self.file(for: asset) else { return false }

        let isSent = await withCheckedContinuation { continuation in
            guard let presenter = Self.topViewController() else {
                continuation.resume(returning: false)
                return
            }
            let once = ResumeOnce(continuation)
            let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            controller.completionWithItemsHandler = { _, completed, _, _ in
                MainActor.assumeIsolated { once.resume(completed) }
            }
            if let popover = controller.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            presenter.present(controller, animated: true)
        }
        if isSent { ActivityLog.shared() }
        return isSent
    }

    /// A deck's «Поделиться» swipe that asks first.
    func swipeConfirm<Item>(asset: @escaping (Item) -> PHAsset) -> SwipeConfirmAction<Item> {
        SwipeConfirmAction(action: .share) { [weak self] item in
            await self?.share(asset(item)) ?? false
        }
    }

    // MARK: File

    /// Where the copies wait for the share sheet; one share at a time.
    private static var folder: URL {
        URL.temporaryDirectory.appending(path: "SwipeShare", directoryHint: .isDirectory)
    }

    /// Drops the last share's copy. Called before each share and at launch.
    static func clearLeftovers() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A temporary copy in its own folder. Photos go as JPEG, which every app opens;
    /// videos as the original file.
    private static func file(for asset: PHAsset) async throws -> URL {
        let folder = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        if asset.mediaType == .video {
            return try await ShareableVideo(asset: asset).exportFile(into: folder)
        }
        let data = try await ShareablePhoto(asset: asset).jpegData()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? "Photo"
        let name = (original as NSString).deletingPathExtension
        let url = folder.appending(path: "\(name.isEmpty ? "Photo" : name).jpg")
        try data.write(to: url)
        return url
    }

    // MARK: Presenting

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

/// The share sheet's completion can come more than once; the swipe hears only the first.
@MainActor
private final class ResumeOnce {
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: Bool) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
