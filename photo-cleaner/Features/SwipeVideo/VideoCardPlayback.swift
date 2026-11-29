import AVFoundation
import Observation
import Photos
import SwiftUI
import UIKit

/// Loops the top card's video. Starts muted; fades in over the poster once frames arrive.
@MainActor
@Observable
final class VideoCardPlayback {
    private(set) var player: AVQueuePlayer?
    /// First frame is on screen — the player can replace the poster.
    private(set) var isReady = false
    private(set) var isPaused = false
    /// 0…1 position in the current loop.
    private(set) var progress: Double = 0

    var isMuted = true {
        didSet { player?.isMuted = isMuted }
    }

    private var looper: AVPlayerLooper?
    private var timeObserver: Any?
    private var loadedID: String?

    func load(_ video: LibraryVideo) async {
        guard loadedID != video.id else {
            if !isPaused { player?.play() }
            return
        }
        stop()
        loadedID = video.id

        guard let item = await Self.playerItem(for: video.asset), !Task.isCancelled, loadedID == video.id else { return }

        let player = AVQueuePlayer()
        player.isMuted = isMuted
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.actionAtItemEnd = .advance
        looper = AVPlayerLooper(player: player, templateItem: item)

        let duration = max(video.duration, 0.1)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let seconds = time.seconds
                guard seconds.isFinite else { return }
                self.progress = min(1, max(0, seconds / duration))
                if !self.isReady, seconds > 0.01 {
                    withAnimation(.easeOut(duration: 0.35)) { self.isReady = true }
                }
            }
        }
        self.player = player
        isPaused = false
        player.play()
    }

    func togglePause() {
        guard let player else { return }
        isPaused.toggle()
        isPaused ? player.pause() : player.play()
    }

    /// Pauses without forgetting the video (e.g. while a sheet covers the card).
    func pause() {
        player?.pause()
    }

    func stop() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        looper?.disableLooping()
        looper = nil
        player?.pause()
        player?.removeAllItems()
        player = nil
        loadedID = nil
        isReady = false
        isPaused = false
        progress = 0
    }

    /// Streams from iCloud when needed, so playback starts quickly even for videos not on the device.
    private static func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic
            options.version = .current
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                nonisolated(unsafe) let item = item
                continuation.resume(returning: item)
            }
        }
    }

    // MARK: Audio

    /// Muted video mixes with the user's music; sound on takes over like any video player.
    static func configureAudio(muted: Bool) {
        let session = AVAudioSession.sharedInstance()
        if muted {
            try? session.setCategory(.ambient, mode: .moviePlayback, options: [.mixWithOthers])
        } else {
            try? session.setCategory(.playback, mode: .moviePlayback)
            try? session.setActive(true)
        }
    }
}

// MARK: - Layer

/// Bare `AVPlayerLayer` — no system controls.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
}
