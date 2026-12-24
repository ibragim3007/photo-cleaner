import Observation
import Photos
import SwiftUI
import UIKit

/// One video in a compression run.
struct CompressJob: Identifiable, Equatable {
    enum State: Equatable {
        case waiting
        case downloading(Double)
        case compressing(Double)
        case saving
        case done(newBytes: Int64)
        /// Already efficient — re-encoding wouldn't make it noticeably smaller.
        case skipped
        case failed(String)
        case cancelled
    }

    let video: LibraryVideo
    var state: State = .waiting
    /// Short side of the output frame, once the plan is known.
    var outputShortSide: Double?
    /// The compressed copy in the library, once it's saved.
    var compressedAssetID: String?
    var id: String { video.id }

    /// Compressed and saved — the before/after comparison can open.
    var canCompare: Bool { savedBytes > 0 && compressedAssetID != nil }

    /// 0…1 share of this job's work.
    var progress: Double {
        switch state {
        case .waiting: 0
        case .downloading(let p): p * 0.1
        case .compressing(let p): 0.1 + p * 0.86
        case .saving: 0.97
        case .done, .skipped, .failed, .cancelled: 1
        }
    }

    var isActive: Bool {
        switch state {
        case .downloading, .compressing, .saving: true
        default: false
        }
    }

    var savedBytes: Int64 {
        if case .done(let newBytes) = state { return max(0, video.bytes - newBytes) }
        return 0
    }
}

@MainActor
@Observable
final class VideoCompressViewModel {
    // MARK: Library

    enum LibraryState: Equatable { case loading, denied, empty, ready }

    private(set) var libraryState: LibraryState = .loading
    private(set) var swipeRevision = 0
    private(set) var videos: [LibraryVideo] = [] {
        didSet { swipeRevision &+= 1 }
    }
    var selection: Set<String> = []

    /// A video went into the vault from a swipe card: it's no longer in the library.
    func forgetHidden(_ id: String) {
        videos.removeAll { $0.id == id }
        selection.remove(id)
    }

    var totalBytes: Int64 { videos.reduce(0) { $0 + $1.bytes } }
    var selectedVideos: [LibraryVideo] { videos.filter { selection.contains($0.id) } }
    var selectedBytes: Int64 { selectedVideos.reduce(0) { $0 + $1.bytes } }
    var allSelected: Bool { !videos.isEmpty && selection.count == videos.count }

    // MARK: Setup

    enum Quality: Hashable, CaseIterable {
        case lossless, reduced

        var title: String {
            switch self {
            case .lossless: String(localized: "Lossless")
            case .reduced: String(localized: "Compact")
            }
        }

        var glyph: DSGlyph {
            switch self {
            case .lossless: .shield
            case .reduced: .squeeze
            }
        }
    }

    var quality: Quality = .lossless
    /// Share to cut in `.reduced` mode, on top of what `.lossless` saves.
    var reduction: Double = 0.5
    static let reductionRange: ClosedRange<Double> = 0.1...0.9

    /// Real codec/bitrate info, loaded for the selection in the background.
    private(set) var probes: [String: VideoProbe] = [:]
    private(set) var isProbing = false
    /// Videos `loadProbes` has been through, readable or not.
    private var probedIDs: Set<String> = []
    /// Every selected video was looked at: the estimate won't move by itself anymore.
    var isEstimateReady: Bool { selection.isSubset(of: probedIDs) }

    var mode: CompressionMode {
        quality == .lossless ? .lossless : .reduced(reduction)
    }

    func plan(for video: LibraryVideo) -> CompressionPlan? {
        let probe = probes[video.id] ?? VideoProbe.estimate(for: video)
        return CompressionPlanner.plan(for: probe, bytes: video.bytes, mode: mode)
    }

    /// Expected total size after compression (skipped videos keep their size).
    var estimatedBytes: Int64 {
        selectedVideos.reduce(0) { $0 + (plan(for: $1)?.estimatedBytes ?? $1.bytes) }
    }

    var estimatedSavings: Int64 { max(0, selectedBytes - estimatedBytes) }

    /// How many selected videos won't get smaller in the current mode.
    var estimatedSkipCount: Int {
        selectedVideos.filter { plan(for: $0) == nil }.count
    }

    /// Resolution change for the heaviest selected video, e.g. ("4K", "1080p").
    var resolutionChange: (from: String, to: String)? {
        guard let video = selectedVideos.first, let plan = plan(for: video) else { return nil }
        let source = probes[video.id]?.shortSide ?? video.shortSide
        let from = DS.Format.resolution(shortSide: source)
        let to = DS.Format.resolution(shortSide: plan.shortSide)
        return (from, to)
    }

    // MARK: Run

    enum Phase: Equatable { case setup, running, finished }

    private(set) var phase: Phase = .setup
    private(set) var jobs: [CompressJob] = []
    private(set) var isCancelling = false
    private(set) var isDeletingOriginals = false
    private(set) var originalsDeleted = false
    var toast: DSToastMessage?

    private var runTask: Task<Void, Never>?
    /// Still in line behind another heavy job: what it waits for («сжатия фото»).
    var waitingBehind: String? { HeavyWork.shared.waitingBehind(self) }
    /// Screen on, background time, and a "come back" reminder while the run lasts.
    @ObservationIgnored private let keepAlive = ForegroundWork(name: "Compress videos")
    /// False when the videos were handed over by another screen (see `prepare(with:reduction:)`).
    private(set) var ownsLibrary = true

    var overallProgress: Double {
        let weights = jobs.map { max($0.video.duration, 1) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return 0 }
        return zip(jobs, weights).reduce(0) { $0 + $1.0.progress * $1.1 } / total
    }

    var currentJob: CompressJob? { jobs.first(where: \.isActive) ?? jobs.first { $0.state == .waiting } }
    var finishedCount: Int { jobs.filter { $0.progress >= 1 }.count }
    var savedBytes: Int64 { jobs.reduce(0) { $0 + $1.savedBytes } }
    var doneJobs: [CompressJob] { jobs.filter { $0.savedBytes > 0 } }
    /// Videos whose before/after can be shown: both files are still in the library.
    var comparableJobs: [CompressJob] { originalsDeleted ? [] : jobs.filter(\.canCompare) }
    var skippedCount: Int { jobs.filter { $0.state == .skipped }.count }
    var failedCount: Int { jobs.filter { if case .failed = $0.state { true } else { false } }.count }

    // MARK: - Library actions

    func load() async {
        var status = PhotoAuthorizationState.from(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        if status == .notDetermined {
            status = .from(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
        }
        guard status == .authorized || status == .limited else {
            libraryState = .denied
            return
        }
        await reload()
    }

    func reload() async {
        if videos.isEmpty { libraryState = .loading }
        let fetched = await Task.detached(priority: .userInitiated) { VideoLibrary.fetchVideos() }.value
        videos = fetched
        let ids = Set(fetched.map(\.id))
        selection.formIntersection(ids)
        libraryState = fetched.isEmpty ? .empty : .ready
    }

    func toggle(_ video: LibraryVideo) {
        if selection.contains(video.id) {
            selection.remove(video.id)
        } else {
            selection.insert(video.id)
        }
    }

    func toggleSelectAll() {
        selection = allSelected ? [] : Set(videos.map(\.id))
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// Reads codec and bitrate of the selected videos that are on the device,
    /// so estimates match the result. iCloud-only videos keep the rough estimate.
    /// Applied all at once, so the total doesn't tick with every video.
    func loadProbes() async {
        guard !isProbing else { return }
        isProbing = true
        defer { isProbing = false }

        let pending = selectedVideos.filter { !probedIDs.contains($0.id) }
        var loaded: [String: VideoProbe] = [:]
        for video in pending {
            guard !Task.isCancelled else { return }
            guard
                let asset = try? await VideoLibrary.avAsset(for: video.asset, allowsNetwork: false),
                let probe = try? await VideoProbe.load(from: asset, fileBytes: video.bytes)
            else { continue }
            loaded[video.id] = probe
        }
        guard !Task.isCancelled else { return }
        withAnimation(DS.Motion.standard) {
            probes.merge(loaded) { _, new in new }
            probedIDs.formUnion(pending.map(\.id))
        }
    }

    // MARK: - Run actions

    func start() {
        guard phase == .setup, !selection.isEmpty else { return }
        jobs = selectedVideos.map { CompressJob(video: $0) }
        isCancelling = false
        originalsDeleted = false
        phase = .running
        DSHaptics.shared.play(.deal)

        keepAlive.begin(reminderTitle: String(localized: "Video compression is paused"))
        // Leaving the screen doesn't stop the run: the snackbar follows it.
        BackgroundJobs.shared.track(self)
        let mode = mode
        runTask = Task { [weak self] in
            await self?.run(mode: mode)
        }
    }

    func cancel() {
        guard phase == .running else { return }
        isCancelling = true
        runTask?.cancel()
    }

    /// Leaving the result screen: clear the selection and refresh the library
    /// (the compressed copies are new videos). The result stays on screen while it pops.
    func finish() {
        BackgroundJobs.shared.release(self)
        selection = []
        probes = [:]
        probedIDs = []
        guard ownsLibrary else { return }
        Task { await reload() }
    }

    /// Opens the flow for videos picked on another screen (e.g. «Свайп видео»),
    /// starting in «Компактно» at the strength that screen's estimates used.
    func prepare(with videos: [LibraryVideo], reduction: Double) {
        guard phase != .running else { return }
        ownsLibrary = false
        self.videos = videos
        selection = Set(videos.map(\.id))
        libraryState = videos.isEmpty ? .empty : .ready
        quality = .reduced
        self.reduction = reduction
        phase = .setup
        jobs = []
        originalsDeleted = false
    }

    /// Fresh setup step for a new selection.
    func prepareSetup() {
        guard phase != .running else { return }
        phase = .setup
        jobs = []
        originalsDeleted = false
    }

    /// Moves the originals of every compressed video to "Recently Deleted" (one system prompt).
    func deleteOriginals() async {
        let assets = doneJobs.map(\.video.asset)
        guard !assets.isEmpty, !isDeletingOriginals else { return }
        isDeletingOriginals = true
        defer { isDeletingOriginals = false }
        do {
            // The originals' full size isn't freed — the compressed copies stay; only the saving is.
            try await PhotoManager.shared.delete(assets: assets, countsAsCleanup: false)
            CleanupProgress.record(doneJobs.reduce(0) { $0 + $1.savedBytes }, source: .compression)
            DSHaptics.shared.play(.delete)
            withAnimation(DS.Motion.standard) { originalsDeleted = true }
            toast = DSToastMessage(symbol: "trash.fill", text: String(localized: "The originals are in Recently Deleted"), swatch: .grape)
        } catch {
            // The user declined the system prompt — nothing to do.
        }
    }

    // MARK: - Pipeline

    private func run(mode: CompressionMode) async {
        // Another compression or a scan may be running: this one waits its turn.
        await HeavyWork.shared.perform(.job, for: self, title: String(localized: "video compression")) { [self] in
            let transcoder = VideoTranscoder()
            for index in jobs.indices {
                if Task.isCancelled {
                    markCancelled(from: index)
                    break
                }
                await process(index, mode: mode, transcoder: transcoder)
                if Task.isCancelled {
                    markCancelled(from: index)
                    break
                }
            }
        }
        // Cancelled while still in line: nothing started.
        if Task.isCancelled { markCancelled(from: 0) }

        keepAlive.end()
        runTask = nil
        // Free compressions pay only for videos saved lighter — a cancelled run keeps the rest.
        CompressCredits.shared.spend(doneJobs.count)
        DSHaptics.shared.play(savedBytes > 0 ? .save : .tap)
        withAnimation(DS.Motion.entrance) { phase = .finished }
    }

    private func process(_ index: Int, mode: CompressionMode, transcoder: VideoTranscoder) async {
        let video = jobs[index].video
        let url = FileManager.default.temporaryDirectory.appending(path: "compressed-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            jobs[index].state = .downloading(0)
            let asset = try await VideoLibrary.avAsset(for: video.asset) { [weak self] progress in
                Task { @MainActor in self?.update(index, ifDownloading: progress) }
            }
            let probe = try await VideoProbe.load(from: asset, fileBytes: video.bytes)
            probes[video.id] = probe

            guard let plan = CompressionPlanner.plan(for: probe, bytes: video.bytes, mode: mode) else {
                jobs[index].state = .skipped
                return
            }
            jobs[index].outputShortSide = plan.shortSide
            if let free = DeviceStorage.current()?.free, free < plan.estimatedBytes + 300_000_000 {
                throw CompressionError.notEnoughSpace
            }

            jobs[index].state = .compressing(0)
            try await transcoder.transcode(asset, plan: plan, to: url) { [weak self] progress in
                Task { @MainActor in self?.update(index, ifCompressing: progress) }
            }
            try Task.checkCancellation()

            let newBytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            guard newBytes > 0, Double(newBytes) < Double(video.bytes) * (1 - CompressionPlanner.minimumGain / 2) else {
                jobs[index].state = .skipped
                return
            }

            jobs[index].state = .saving
            let compressedID = try await VideoLibrary.saveCompressedVideo(at: url, replacing: video.asset)
            withAnimation(DS.Motion.standard) {
                jobs[index].compressedAssetID = compressedID
                jobs[index].state = .done(newBytes: newBytes)
            }
            DSHaptics.shared.play(.tap)
        } catch {
            if Task.isCancelled || error is CancellationError {
                jobs[index].state = .cancelled
            } else {
                jobs[index].state = .failed((error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn't compress"))
            }
        }
    }

    private func update(_ index: Int, ifDownloading progress: Double) {
        guard jobs.indices.contains(index), case .downloading = jobs[index].state else { return }
        jobs[index].state = .downloading(progress)
    }

    private func update(_ index: Int, ifCompressing progress: Double) {
        guard jobs.indices.contains(index), case .compressing = jobs[index].state else { return }
        jobs[index].state = .compressing(progress)
    }

    private func markCancelled(from index: Int) {
        for i in index..<jobs.count where jobs[i].state == .waiting || jobs[i].isActive {
            jobs[i].state = .cancelled
        }
    }
}

// MARK: - Background job

extension VideoCompressViewModel: BackgroundJob {
    /// The run is going: leaving the screen hands it to the snackbar.
    var isBusy: Bool { phase == .running }

    var jobMode: AppMode { .compressVideos }
    var keepsResult: Bool { true }

    var jobStatus: BackgroundJobStatus? {
        switch phase {
        case .setup:
            return nil
        case .running:
            if !isCancelling, let waitingBehind {
                return BackgroundJobStatus(
                    title: String(localized: "Video compression is queued"),
                    detail: String(localized: "Starts after \(waitingBehind)"),
                    progress: 0,
                    isQueued: true
                )
            }
            let saved = savedBytes > 0 ? " · −\(DS.Format.bytes(savedBytes))" : ""
            return BackgroundJobStatus(
                title: isCancelling ? String(localized: "Stopping…") : String(localized: "Compressing videos"),
                detail: String(localized: "\(min(finishedCount + 1, jobs.count)) of \(jobs.count)") + saved,
                progress: overallProgress,
                canCancel: !isCancelling
            )
        case .finished:
            return BackgroundJobStatus(
                title: savedBytes > 0 ? String(localized: "Videos compressed") : String(localized: "Compression finished"),
                detail: savedBytes > 0 ? String(localized: "Delete the originals to free up \(DS.Format.bytes(savedBytes))") : String(localized: "See the result"),
                progress: nil
            )
        }
    }

    func cancelJob() { cancel() }
}
