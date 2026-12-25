import AVFoundation
import Observation
import Photos
import SwiftUI
import UIKit

/// Loops the top card's video. Starts muted; fades in over the poster once frames arrive.
/// The timeline can be scrubbed: playback holds while the finger is down and frames follow it.
///
/// Built to stay cool: plays in standard dynamic range (no HDR brightness boost),
/// asks Photos for a medium-quality stream, and reports the position only every
/// `tick` seconds — the playback line animates in between on its own.
@MainActor
@Observable
final class VideoCardPlayback {
    /// How often the position is reported to SwiftUI.
    static let tick: Double = 1

    private(set) var player: AVQueuePlayer?
    /// First frame is on screen — the player can replace the poster.
    private(set) var isReady = false
    private(set) var isPaused = false
    /// 0…1 position in the current loop, refreshed every `tick`.
    private(set) var progress: Double = 0
    /// Length of one loop in seconds.
    private(set) var duration: Double = 0.1
    /// Paused while the app is in the background; resumes on return.
    private var isSuspended = false
    /// Finger is on the timeline.
    private(set) var isScrubbing = false
    /// A seek is in flight; the next one waits for it (chase-seek), so frames never queue up.
    private var isSeeking = false
    /// Latest position asked for while a seek was still running, in seconds.
    @ObservationIgnored private var pendingSeek: Double?

    /// Video is actually moving — the playback line runs only then.
    var isPlaying: Bool { player != nil && isReady && !isPaused && !isSuspended && !isScrubbing && !isSeeking }
    /// Frames are on screen, so the timeline can be dragged.
    var canScrub: Bool { player != nil && isReady }
    /// Current position in seconds.
    var elapsed: Double { progress * duration }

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
        // A card preview doesn't need per-frame HDR metadata processing.
        item.appliesPerFrameHDRDisplayMetadata = false

        let player = AVQueuePlayer()
        player.isMuted = isMuted
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.actionAtItemEnd = .advance
        // iOS turns on subtitles by itself, even ones transcribed from speech: not on a card.
        player.appliesMediaSelectionCriteriaAutomatically = false
        looper = AVPlayerLooper(player: player, templateItem: item)

        let duration = max(video.duration, 0.1)
        self.duration = duration
        // Fires every `tick` and whenever playback starts, stops or jumps (e.g. a new loop).
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: Self.tick, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                // The finger (or a seek on its way) owns the position.
                guard let self, !self.isScrubbing, !self.isSeeking else { return }
                let seconds = time.seconds
                guard seconds.isFinite else { return }
                self.progress = min(1, max(0, seconds / duration))
            }
        }
        self.player = player
        isPaused = false
        if !isSuspended { player.play() }
    }

    /// Called once the player layer has a frame to show.
    func markReady() {
        guard player != nil, !isReady else { return }
        withAnimation(.easeOut(duration: 0.35)) { isReady = true }
    }

    func togglePause() {
        guard player != nil else { return }
        isPaused.toggle()
        isPaused ? player?.pause() : playIfIdle()
    }

    /// App left the foreground: pause without forgetting the video or the user's own pause.
    func suspend() {
        isSuspended = true
        player?.pause()
        endScrub()
    }

    /// Back in the foreground: continue unless the user paused it.
    func resume() {
        isSuspended = false
        playIfIdle()
    }

    // MARK: Scrubbing

    /// Finger down on the timeline: hold playback, keep the user's own pause as it was.
    func beginScrub() {
        guard canScrub, !isScrubbing else { return }
        isScrubbing = true
        player?.pause()
    }

    /// Moves to `fraction` (0…1) of the video; the frame follows as fast as the decoder allows.
    func scrub(to fraction: Double) {
        guard isScrubbing else { return }
        progress = min(1, max(0, fraction))
        seek(to: elapsed)
    }

    /// Finger up: play on from here, unless the video was paused before.
    func endScrub() {
        guard isScrubbing else { return }
        isScrubbing = false
        playIfIdle()
    }

    /// Jumps by `seconds` (VoiceOver actions).
    func skip(by seconds: Double) {
        guard canScrub else { return }
        progress = min(1, max(0, (elapsed + seconds) / duration))
        player?.pause()
        seek(to: elapsed)
    }

    /// Chase-seek: one exact seek at a time, always to the newest position asked for.
    private func seek(to seconds: Double) {
        // Never land on the very last frame: the looper would jump straight back to 0.
        pendingSeek = min(max(0, seconds), max(0, duration - 0.05))
        guard !isSeeking else { return }
        seekToPending()
    }

    private func seekToPending() {
        guard let player, let seconds = pendingSeek else {
            isSeeking = false
            playIfIdle()
            return
        }
        pendingSeek = nil
        isSeeking = true
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        let id = loadedID
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                // A newer video took over meanwhile — its player has its own state.
                guard let self, self.loadedID == id else { return }
                self.seekToPending()
            }
        }
    }

    private func playIfIdle() {
        guard !isScrubbing, !isSeeking, !isPaused, !isSuspended else { return }
        player?.play()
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
        isScrubbing = false
        isSeeking = false
        pendingSeek = nil
        progress = 0
    }

    /// Streams from iCloud when needed. Medium quality is plenty for a card and far
    /// cheaper to download and decode than a 4K original. Cancelled with the task.
    private static func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        let request = PlayerItemRequest()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .mediumQualityFormat
                options.version = .current
                let id = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                    nonisolated(unsafe) let item = item
                    request.finish(item)
                }
                request.track(id)
            }
        } onCancel: {
            request.cancel()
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

/// Ties one Photos player-item request to one continuation; cancels it if the task goes away.
nonisolated private final class PlayerItemRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<AVPlayerItem?, Never>?
    private var requestID: PHImageRequestID?
    private var isCancelled = false

    func begin(_ continuation: CheckedContinuation<AVPlayerItem?, Never>) -> Bool {
        lock.lock()
        if isCancelled {
            lock.unlock()
            continuation.resume(returning: nil)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func track(_ id: PHImageRequestID) {
        lock.lock()
        if isCancelled {
            lock.unlock()
            PHImageManager.default().cancelImageRequest(id)
            return
        }
        requestID = id
        lock.unlock()
    }

    func finish(_ item: AVPlayerItem?) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        nonisolated(unsafe) let item = item
        continuation?.resume(returning: item)
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let id = requestID
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        if let id { PHImageManager.default().cancelImageRequest(id) }
        continuation?.resume(returning: nil)
    }
}

// MARK: - Layer

/// Bare `AVPlayerLayer` — no system controls. Renders in standard dynamic range, so
/// HDR clips don't push the display into its power-hungry EDR brightness mode.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    /// `.resizeAspect` letterboxes the whole frame; `.resizeAspectFill` fills and crops.
    var gravity: AVLayerVideoGravity = .resizeAspect
    /// Called on the main thread once the layer has a frame to show.
    var onReady: () -> Void = {}

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var onReady: () -> Void = {}
        private var readyObservation: NSKeyValueObservation?

        override init(frame: CGRect) {
            super.init(frame: frame)
            playerLayer.videoGravity = .resizeAspect
            playerLayer.preferredDynamicRange = .standard
            isUserInteractionEnabled = false
            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                DispatchQueue.main.async { self?.onReady() }
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.onReady = onReady
        view.playerLayer.videoGravity = gravity
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.onReady = onReady
        if view.playerLayer.videoGravity != gravity {
            view.playerLayer.videoGravity = gravity
        }
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
}

// MARK: - Playback line

/// Stories-style progress line animated by Core Animation on the render server.
/// SwiftUI hands it the position once per `VideoCardPlayback.tick`; between ticks
/// the main thread does nothing.
struct PlaybackLineView: UIViewRepresentable {
    var progress: Double
    var isPlaying: Bool
    /// Seconds for a full line.
    var duration: Double

    final class LineView: UIView {
        private let track = CALayer()
        private let fill = CALayer()
        private var progress: Double = 0
        private var isPlaying = false
        private var duration: Double = 1

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            // White on any frame (and on the compare screen's black): a see-through track, solid fill.
            track.backgroundColor = UIColor(DS.Palette.textOnColor).withAlphaComponent(0.3).cgColor
            fill.backgroundColor = UIColor(DS.Palette.textOnColor).cgColor
            fill.anchorPoint = CGPoint(x: 0, y: 0.5)
            layer.addSublayer(track)
            layer.addSublayer(fill)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            track.frame = bounds
            track.cornerRadius = bounds.height / 2
            fill.cornerRadius = bounds.height / 2
            fill.position = CGPoint(x: 0, y: bounds.midY)
            CATransaction.commit()
            sync()
        }

        func update(progress: Double, isPlaying: Bool, duration: Double) {
            guard progress != self.progress || isPlaying != self.isPlaying || duration != self.duration else { return }
            self.progress = progress
            self.isPlaying = isPlaying
            self.duration = duration
            sync()
        }

        private func width(_ value: Double) -> CGFloat {
            max(bounds.height, bounds.width * CGFloat(min(1, max(0, value))))
        }

        /// Snaps to the reported position, then (if playing) runs to the end of the loop;
        /// the next report re-syncs it, so it never drifts.
        private func sync() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.removeAnimation(forKey: "run")
            fill.bounds = CGRect(x: 0, y: 0, width: width(progress), height: bounds.height)
            CATransaction.commit()

            guard isPlaying, bounds.width > 0, progress < 1, duration > 0 else { return }
            let run = CABasicAnimation(keyPath: "bounds.size.width")
            run.fromValue = width(progress)
            run.toValue = width(1)
            run.duration = (1 - progress) * duration
            run.timingFunction = CAMediaTimingFunction(name: .linear)
            run.fillMode = .forwards
            run.isRemovedOnCompletion = false
            fill.add(run, forKey: "run")
        }
    }

    func makeUIView(context: Context) -> LineView { LineView() }

    func updateUIView(_ view: LineView, context: Context) {
        view.update(progress: progress, isPlaying: isPlaying, duration: duration)
    }
}
