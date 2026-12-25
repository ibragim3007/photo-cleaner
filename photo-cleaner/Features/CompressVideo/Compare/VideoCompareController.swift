import AVFoundation
import Observation
import Photos
import SwiftUI

/// One compressed video and its original, as the comparison shows them.
struct VideoComparePair: Identifiable, Hashable {
    let original: PHAsset
    let compressedID: String
    let originalBytes: Int64
    let compressedBytes: Int64
    let originalShortSide: Double
    let compressedShortSide: Double

    var id: String { original.localIdentifier }
    var duration: TimeInterval { original.duration }
    /// Display aspect ratio (width / height), rotation already applied by Photos.
    var aspectRatio: CGFloat {
        guard original.pixelHeight > 0 else { return 9 / 16 }
        return CGFloat(original.pixelWidth) / CGFloat(original.pixelHeight)
    }
    var savedShare: Double {
        originalBytes > 0 ? Double(max(0, originalBytes - compressedBytes)) / Double(originalBytes) : 0
    }

    init?(job: CompressJob) {
        guard case .done(let newBytes) = job.state, let compressedID = job.compressedAssetID else { return nil }
        original = job.video.asset
        self.compressedID = compressedID
        originalBytes = job.video.bytes
        compressedBytes = newBytes
        originalShortSide = job.video.shortSide
        compressedShortSide = job.outputShortSide ?? job.video.shortSide
    }
}

/// Plays the original and the compressed copy in lockstep, so the wipe between
/// them shows the same frame on both sides.
///
/// Both players start on the same host-clock instant (`setRate(_:time:atHostTime:)`)
/// and run off that clock, so they stay together; a cheap check every `tick`
/// re-aligns them if one ever slips. One pair is loaded at a time — switching
/// videos reuses the same two players and layers.
@MainActor
@Observable
final class VideoCompareController {
    enum Phase: Equatable {
        /// `download` is 0…1 while the original comes from iCloud.
        case loading(download: Double?)
        case ready
        case failed
    }

    /// How often the position is reported to SwiftUI; the line animates in between.
    static let tick: Double = 0.5

    @ObservationIgnored let before = AVPlayer()
    @ObservationIgnored let after = AVPlayer()

    private(set) var phase: Phase = .loading(download: nil)
    /// Both layers have a frame (reported by the surface, in any order with `phase`).
    private var layersReady = false
    /// Loaded and both layers show a frame — the poster can fade out.
    var isOnScreen: Bool { phase == .ready && layersReady }
    private(set) var isPaused = false
    private(set) var isScrubbing = false
    /// 0…1 position, refreshed every `tick`.
    private(set) var progress: Double = 0
    private(set) var duration: Double = 0.1
    private var isSuspended = false
    private var isSeeking = false

    var isMuted = true {
        didSet {
            guard isMuted != oldValue else { return }
            after.isMuted = isMuted
            VideoCardPlayback.configureAudio(muted: isMuted)
        }
    }

    var isPlaying: Bool { phase == .ready && !isPaused && !isSuspended && !isScrubbing && !isSeeking }
    var elapsed: Double { progress * duration }

    @ObservationIgnored private var loadedID: String?
    @ObservationIgnored private var pendingSeek: Double?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var lastResync: TimeInterval = 0

    init() {
        for player in [before, after] {
            // Required for host-time sync; local files never need to wait anyway.
            player.automaticallyWaitsToMinimizeStalling = false
            player.actionAtItemEnd = .pause
            player.isMuted = true
            // No automatic subtitles over the comparison.
            player.appliesMediaSelectionCriteriaAutomatically = false
        }
    }

    // MARK: Loading

    func load(_ pair: VideoComparePair) async {
        guard loadedID != pair.id else { return }
        reset()
        loadedID = pair.id
        let id = pair.id

        guard let compressed = PHAsset.fetchAssets(withLocalIdentifiers: [pair.compressedID], options: nil).firstObject else {
            phase = .failed
            return
        }

        do {
            async let afterAsset = Self.video(for: compressed, id: id, reportsDownload: false, controller: self)
            async let beforeAsset = Self.video(for: pair.original, id: id, reportsDownload: true, controller: self)
            let (afterVideo, beforeVideo) = try await (afterAsset, beforeAsset)
            guard !Task.isCancelled, loadedID == id else { return }

            async let afterLength = afterVideo.load(.duration)
            async let beforeLength = beforeVideo.load(.duration)
            let end = CMTimeMinimum(try await afterLength, try await beforeLength)
            guard !Task.isCancelled, loadedID == id else { return }

            let beforeItem = AVPlayerItem(asset: beforeVideo)
            let afterItem = AVPlayerItem(asset: afterVideo)
            for item in [beforeItem, afterItem] {
                // Same SDR rendering on both sides: a fair comparison, and no EDR power draw.
                item.appliesPerFrameHDRDisplayMetadata = false
                item.forwardPlaybackEndTime = end
            }
            duration = max(end.seconds.isFinite ? end.seconds : pair.duration, 0.1)
            before.replaceCurrentItem(with: beforeItem)
            after.replaceCurrentItem(with: afterItem)

            async let beforeReady = Self.waitUntilReady(beforeItem)
            async let afterReady = Self.waitUntilReady(afterItem)
            let ready = await (beforeReady, afterReady)
            guard !Task.isCancelled, loadedID == id else { return }
            guard ready.0, ready.1 else {
                phase = .failed
                return
            }

            observe(afterItem)
            withAnimation(DS.Motion.standard) { phase = .ready }
            playIfIdle()
        } catch {
            guard loadedID == id, !Task.isCancelled else { return }
            withAnimation(DS.Motion.standard) { phase = .failed }
        }
    }

    /// Called by the surface whenever both layers gain or lose a frame.
    func setLayersReady(_ ready: Bool) {
        guard ready != layersReady else { return }
        withAnimation(.easeOut(duration: 0.3)) { layersReady = ready }
    }

    /// The video from the device if it's there; only a video that isn't comes from iCloud,
    /// with its progress on screen. Photos can report "progress" for local files too
    /// (while it prepares them), so the progress handler alone can't tell the two apart.
    private static func video(
        for asset: PHAsset,
        id: String,
        reportsDownload: Bool,
        controller: VideoCompareController
    ) async throws -> AVAsset {
        if let local = try? await VideoLibrary.avAsset(for: asset, allowsNetwork: false) {
            return local
        }
        try Task.checkCancellation()
        guard reportsDownload else { return try await VideoLibrary.avAsset(for: asset) }
        controller.reportDownload(0, for: id)
        return try await VideoLibrary.avAsset(for: asset) { [weak controller] progress in
            Task { @MainActor in controller?.reportDownload(progress, for: id) }
        }
    }

    private func reportDownload(_ progress: Double, for id: String) {
        guard loadedID == id, case .loading = phase else { return }
        phase = .loading(download: progress)
    }

    /// Waits for the item to become playable. Plain KVO with the current value first,
    /// so a status change can never slip by unobserved.
    private static func waitUntilReady(_ item: AVPlayerItem) async -> Bool {
        let waiter = ItemReadyWaiter()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiter.start(item, continuation)
            }
        } onCancel: {
            waiter.finish(false)
        }
    }

    // MARK: Playback

    func togglePause() {
        guard phase == .ready else { return }
        isPaused.toggle()
        if isPaused {
            pauseBoth()
        } else {
            playIfIdle()
        }
    }

    /// App left the foreground.
    func suspend() {
        isSuspended = true
        endScrub()
        pauseBoth()
    }

    func resume() {
        isSuspended = false
        playIfIdle()
    }

    /// Starts both players from the same frame at the same host-clock instant.
    private func playIfIdle() {
        guard phase == .ready, !isPaused, !isSuspended, !isScrubbing, !isSeeking else { return }
        var start = after.currentTime().seconds
        if !start.isFinite || start >= duration - 0.05 { start = 0 }
        startTogether(at: start)
    }

    private func startTogether(at seconds: Double) {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        let clock = CMClockGetHostTimeClock()
        // A short lead lets both players seek and preroll before the shared instant.
        let hostTime = CMTimeAdd(CMClockGetTime(clock), CMTime(seconds: 0.12, preferredTimescale: 1_000_000_000))
        before.setRate(1, time: time, atHostTime: hostTime)
        after.setRate(1, time: time, atHostTime: hostTime)
        lastResync = ProcessInfo.processInfo.systemUptime
    }

    private func pauseBoth() {
        before.pause()
        after.pause()
    }

    private func observe(_ item: AVPlayerItem) {
        timeObserver = after.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: Self.tick, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.didTick(time) }
        }
        // Both items stop at the shorter length; loop from the start together.
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                self.progress = 0
                self.startTogether(at: 0)
            }
        }
    }

    private func didTick(_ time: CMTime) {
        guard !isScrubbing, !isSeeking else { return }
        let seconds = time.seconds
        guard seconds.isFinite else { return }
        progress = min(1, max(0, seconds / duration))

        // Safety net: if the original ever slips (a slow 4K decode), start both again from here.
        guard isPlaying, after.rate > 0 else { return }
        let drift = abs(before.currentTime().seconds - seconds)
        let now = ProcessInfo.processInfo.systemUptime
        if drift.isFinite, drift > 1.0 / 15, now - lastResync > 1.5 {
            startTogether(at: seconds)
        }
    }

    // MARK: Scrubbing

    func beginScrub() {
        guard phase == .ready, !isScrubbing else { return }
        isScrubbing = true
        pauseBoth()
    }

    func scrub(to fraction: Double) {
        guard isScrubbing else { return }
        progress = min(1, max(0, fraction))
        seek(to: elapsed)
    }

    func endScrub() {
        guard isScrubbing else { return }
        isScrubbing = false
        playIfIdle()
    }

    /// Jumps by `seconds` (VoiceOver).
    func skip(by seconds: Double) {
        guard phase == .ready else { return }
        progress = min(1, max(0, (elapsed + seconds) / duration))
        pauseBoth()
        seek(to: elapsed)
    }

    /// Chase-seek: both players land exactly on the same frame, one seek at a time,
    /// always to the newest position — frames never queue up behind the finger.
    private func seek(to seconds: Double) {
        pendingSeek = min(max(0, seconds), max(0, duration - 0.05))
        guard !isSeeking else { return }
        seekToPending()
    }

    private func seekToPending() {
        guard let seconds = pendingSeek else {
            isSeeking = false
            playIfIdle()
            return
        }
        pendingSeek = nil
        isSeeking = true
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        let id = loadedID
        let group = DispatchGroup()
        for player in [before, after] {
            group.enter()
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in group.leave() }
        }
        group.notify(queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.loadedID == id else { return }
                self.seekToPending()
            }
        }
    }

    // MARK: Teardown

    /// Leaves the screen: stops both players and hands audio back to other apps.
    func stop() {
        let hadSound = !isMuted
        reset()
        isMuted = true
        if hadSound {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func reset() {
        if let timeObserver { after.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        pauseBoth()
        before.replaceCurrentItem(with: nil)
        after.replaceCurrentItem(with: nil)
        loadedID = nil
        pendingSeek = nil
        isSeeking = false
        isScrubbing = false
        isPaused = false
        progress = 0
        phase = .loading(download: nil)
    }
}

/// One wait for one item's `readyToPlay`; resumes exactly once.
nonisolated private final class ItemReadyWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var observation: NSKeyValueObservation?
    private var result: Bool?

    func start(_ item: AVPlayerItem, _ continuation: CheckedContinuation<Bool, Never>) {
        lock.lock()
        if let result {
            // Cancelled before it began.
            lock.unlock()
            continuation.resume(returning: result)
            return
        }
        self.continuation = continuation
        lock.unlock()

        let observation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            switch item.status {
            case .readyToPlay: self?.finish(true)
            case .failed: self?.finish(false)
            default: break
            }
        }
        lock.lock()
        if result == nil { self.observation = observation } else { observation.invalidate() }
        lock.unlock()
    }

    func finish(_ value: Bool) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = value
        let continuation = self.continuation
        self.continuation = nil
        let observation = self.observation
        self.observation = nil
        lock.unlock()
        observation?.invalidate()
        continuation?.resume(returning: value)
    }
}

// MARK: - Surface

/// Both videos stacked in one view: the compressed copy underneath, the original
/// on top, cut off at `split`. The wipe and zoom live on Core Animation layers,
/// so dragging the divider never re-lays out or re-renders the video.
struct VideoCompareSurface: UIViewRepresentable {
    let before: AVPlayer
    let after: AVPlayer
    /// 0…1 share of the width that shows the original.
    var split: CGFloat
    var zoom: CGFloat
    /// Unit point the zoom grows from.
    var zoomAnchor: UnitPoint
    /// Both layers have (true) or lost (false) a frame to show.
    var onReadyChange: (Bool) -> Void

    final class SurfaceView: UIView {
        let afterLayer = AVPlayerLayer()
        let beforeLayer = AVPlayerLayer()
        private let beforeHost = CALayer()
        private let wipe = CALayer()
        var onReadyChange: (Bool) -> Void = { _ in }

        private var split: CGFloat = 0.5
        private var zoom: CGFloat = 1
        private var anchor: UnitPoint = .center
        private var observations: [NSKeyValueObservation] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            clipsToBounds = true
            for playerLayer in [afterLayer, beforeLayer] {
                playerLayer.videoGravity = .resizeAspect
                playerLayer.preferredDynamicRange = .standard
            }
            wipe.backgroundColor = UIColor.black.cgColor
            beforeHost.mask = wipe
            beforeHost.addSublayer(beforeLayer)
            layer.addSublayer(afterLayer)
            layer.addSublayer(beforeHost)

            observations = [afterLayer, beforeLayer].map { playerLayer in
                playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                    DispatchQueue.main.async { self?.reportReadyIfNeeded() }
                }
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for target in [afterLayer, beforeHost, beforeLayer] as [CALayer] {
                target.transform = CATransform3DIdentity
                target.frame = bounds
            }
            applyWipe()
            applyZoom()
            CATransaction.commit()
        }

        func update(split: CGFloat, zoom: CGFloat, anchor: UnitPoint) {
            if split != self.split {
                self.split = split
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                applyWipe()
                CATransaction.commit()
            }
            if zoom != self.zoom || anchor != self.anchor {
                self.zoom = zoom
                self.anchor = anchor
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.45)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
                applyZoom()
                CATransaction.commit()
            }
        }

        func reportReadyIfNeeded() {
            onReadyChange(afterLayer.isReadyForDisplay && beforeLayer.isReadyForDisplay)
        }

        private func applyWipe() {
            wipe.frame = CGRect(x: 0, y: 0, width: bounds.width * split, height: bounds.height)
        }

        /// Scales both videos around the same point, so the wipe still lines up.
        private func applyZoom() {
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let point = CGPoint(x: bounds.width * anchor.x, y: bounds.height * anchor.y)
            let transform = CGAffineTransform(translationX: (point.x - center.x) * (1 - zoom), y: (point.y - center.y) * (1 - zoom))
                .scaledBy(x: zoom, y: zoom)
            afterLayer.setAffineTransform(transform)
            beforeLayer.setAffineTransform(transform)
        }
    }

    func makeUIView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.afterLayer.player = after
        view.beforeLayer.player = before
        view.onReadyChange = onReadyChange
        view.update(split: split, zoom: zoom, anchor: zoomAnchor)
        return view
    }

    func updateUIView(_ view: SurfaceView, context: Context) {
        view.onReadyChange = onReadyChange
        view.update(split: split, zoom: zoom, anchor: zoomAnchor)
    }
}
