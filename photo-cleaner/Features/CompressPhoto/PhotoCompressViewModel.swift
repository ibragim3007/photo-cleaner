import Observation
import Photos
import SwiftUI
import UIKit

/// One photo in a compression run.
struct PhotoJob: Identifiable, Equatable {
    enum State: Equatable {
        case waiting
        case downloading(Double)
        case compressing
        /// Compressed copy is on disk, waiting for the library swap.
        case ready(newBytes: Int64)
        case replaced(newBytes: Int64)
        /// Already efficient — re-encoding wouldn't make it noticeably smaller.
        case skipped
        case failed(String)
        case cancelled
    }

    let photo: LibraryPhoto
    var state: State = .waiting
    var stillURL: URL?
    var videoURL: URL?
    /// Name the replacement is saved under.
    var filename: String?
    var outputMegapixels: Double?
    var id: String { photo.id }

    /// 0…1 share of this job's work.
    var progress: Double {
        switch state {
        case .waiting: 0
        case .downloading(let p): p * 0.35
        case .compressing: 0.6
        case .ready, .replaced, .skipped, .failed, .cancelled: 1
        }
    }

    var isActive: Bool {
        switch state {
        case .downloading, .compressing: true
        default: false
        }
    }

    var newBytes: Int64? {
        switch state {
        case .ready(let bytes), .replaced(let bytes): bytes
        default: nil
        }
    }

    var savedBytes: Int64 {
        newBytes.map { max(0, photo.bytes - $0) } ?? 0
    }
}

@MainActor
@Observable
final class PhotoCompressViewModel {
    /// Two modes share the pipeline: re-encoding photos, and turning Live Photos into stills.
    enum Goal {
        case compress, removeLive

        var mode: AppMode { self == .removeLive ? .livePhotos : .compressPhotos }
    }

    let goal: Goal

    init(goal: Goal = .compress) {
        self.goal = goal
        preset = goal == .removeLive ? .removeLive : .gentle
    }

    // MARK: Library

    enum LibraryState: Equatable { case loading, denied, empty, ready }

    enum Filter: Hashable, CaseIterable {
        case all, screenshots

        var title: String {
            switch self {
            case .all: String(localized: "All")
            case .screenshots: String(localized: "Screenshots")
            }
        }
    }

    private(set) var libraryState: LibraryState = .loading
    private(set) var swipeRevision = 0
    private(set) var photos: [LibraryPhoto] = [] {
        didSet { swipeRevision &+= 1 }
    }
    /// (done, total) while sizes are being read.
    private(set) var scanProgress: (done: Int, total: Int) = (0, 0)
    var filter: Filter = .all
    var selection: Set<String> = []

    /// A photo went into the vault from a swipe card: it's no longer in the library.
    func forgetHidden(_ id: String) {
        photos.removeAll { $0.id == id }
        selection.remove(id)
    }

    var availableFilters: [Filter] {
        goal == .compress && photos.contains(where: \.isScreenshot) ? [.all, .screenshots] : [.all]
    }

    var visiblePhotos: [LibraryPhoto] {
        switch filter {
        case .all: photos
        case .screenshots: photos.filter(\.isScreenshot)
        }
    }

    var totalBytes: Int64 { photos.reduce(0) { $0 + $1.bytes } }
    /// What dropping Live from every photo here frees.
    var totalLiveSavings: Int64 { photos.reduce(0) { $0 + $1.liveSavings } }
    var selectedPhotos: [LibraryPhoto] { photos.filter { selection.contains($0.id) } }
    var selectedBytes: Int64 { selectedPhotos.reduce(0) { $0 + $1.bytes } }
    var selectedLiveSavings: Int64 { selectedPhotos.reduce(0) { $0 + $1.liveSavings } }
    var allVisibleSelected: Bool {
        let visible = visiblePhotos
        return !visible.isEmpty && visible.allSatisfy { selection.contains($0.id) }
    }

    // MARK: Setup

    enum Preset: Hashable, CaseIterable {
        case gentle, compact
        /// Drops Live Photo motion, leaves the still untouched.
        case removeLive

        var title: String {
            switch self {
            case .gentle: String(localized: "Gentle")
            case .compact: String(localized: "Compact")
            case .removeLive: String(localized: "No Live")
            }
        }

        var glyph: DSGlyph {
            switch self {
            case .gentle: .shield
            case .compact: .squeeze
            case .removeLive: .live
            }
        }
    }

    /// Dropping Live is a mode of its own on Home. Photos handed over from «Свайп фото»
    /// can still choose it here: they have no other way to it.
    var availablePresets: [Preset] {
        if goal == .removeLive { return [.removeLive] }
        return !ownsLibrary && selectionHasLive ? Preset.allCases : [.gentle, .compact]
    }

    var preset: Preset
    /// How hard to squeeze in `.compact`.
    var strength: Double = 0.5
    static let strengthRange: ClosedRange<Double> = 0.1...0.9
    var keepsLive = true

    var settings: PhotoCompressionSettings {
        switch preset {
        case .removeLive:
            return PhotoCompressionSettings(quality: 1, maxLongSide: nil, keepsLive: false, removesLiveOnly: true)
        case .gentle:
            return PhotoCompressionSettings(quality: 0.7, maxLongSide: nil, keepsLive: keepsLive)
        case .compact:
            let t = (strength - Self.strengthRange.lowerBound) / (Self.strengthRange.upperBound - Self.strengthRange.lowerBound)
            let cap: Int? = switch strength {
            case ..<0.35: nil
            case ..<0.6: 4032 // 12 Мп
            case ..<0.8: 3264 // 8 Мп
            default: 2560 // 5 Мп
            }
            return PhotoCompressionSettings(quality: 0.64 - 0.24 * t, maxLongSide: cap, keepsLive: keepsLive)
        }
    }

    var selectionHasLive: Bool { selectedPhotos.contains(where: \.isLive) }
    var selectedLiveCount: Int { selectedPhotos.filter(\.isLive).count }

    /// Real-encode correction per source format, learned from the preview sample.
    private(set) var calibration: [LibraryPhoto.Format: Double] = [:]
    /// The first sample was encoded (or couldn't be): the estimate no longer moves by itself.
    private(set) var isEstimateReady = false

    /// Stops waiting for a sample that takes long, e.g. one downloading from iCloud.
    func settleEstimate() {
        guard !isEstimateReady else { return }
        withAnimation(DS.Motion.standard) { isEstimateReady = true }
    }

    func estimatedBytes(for photo: LibraryPhoto) -> Int64 {
        let estimate = PhotoEncoder.estimatedBytes(for: photo, settings: settings, calibration: calibration[photo.format] ?? 1)
        // Dropping motion is what was asked for, however little it frees.
        if settings.removesLiveOnly { return estimate }
        return PhotoEncoder.isWorthReplacing(original: photo.bytes, with: estimate) ? estimate : photo.bytes
    }

    var estimatedBytes: Int64 { selectedPhotos.reduce(0) { $0 + estimatedBytes(for: $1) } }

    var estimatedSkipCount: Int {
        selectedPhotos.filter { estimatedBytes(for: $0) == $0.bytes }.count
    }

    /// Resolution change for the heaviest selected photo, e.g. ("24 Мп", "12 Мп").
    var resolutionChange: (from: String, to: String)? {
        guard let photo = selectedPhotos.first else { return nil }
        return (DS.Format.megapixels(photo.megapixels), DS.Format.megapixels(settings.outputMegapixels(for: photo)))
    }

    // MARK: Preview

    /// Selected photo shown in the before / after card.
    var sampleIndex = 0
    private(set) var previewOriginal: UIImage?
    private(set) var previewCompressed: UIImage?
    /// Real size of the sample after compression (still + kept motion).
    private(set) var previewBytes: Int64?
    private(set) var isRenderingPreview = false
    private var sampleData: (id: String, data: Data)?

    var sample: LibraryPhoto? {
        let selected = selectedPhotos
        guard !selected.isEmpty else { return nil }
        return selected[min(sampleIndex, selected.count - 1)]
    }

    func showSample(offset: Int) {
        let count = selectedPhotos.count
        guard count > 1 else { return }
        sampleIndex = (sampleIndex + offset + count) % count
        resetPreview()
    }

    private func resetPreview() {
        sampleData = nil
        previewOriginal = nil
        previewCompressed = nil
        previewBytes = nil
    }

    /// Encodes the sample with the current settings for a true preview and size,
    /// then uses the result to correct the estimates for photos of the same format.
    func renderPreview() async {
        guard let sample else { return }
        let settings = settings
        isRenderingPreview = true
        defer {
            isRenderingPreview = false
            if !Task.isCancelled { settleEstimate() }
        }

        if sampleData?.id != sample.id {
            previewOriginal = nil
            previewCompressed = nil
            previewBytes = nil
            guard let data = try? await PhotoEncoder.imageData(for: sample.asset) else { return }
            guard !Task.isCancelled else { return }
            sampleData = (sample.id, data)
            let original = await Task.detached(priority: .userInitiated) {
                PhotoEncoder.previewImage(from: data, maxPixelSize: Self.previewPixels)
            }.value
            withAnimation(.easeOut(duration: 0.25)) { previewOriginal = original }
        }
        guard let data = sampleData?.data, !Task.isCancelled else { return }

        if settings.removesLiveOnly {
            // The still stays as is — "after" is the same picture, only lighter.
            withAnimation(DS.Motion.standard) {
                previewCompressed = previewOriginal
                previewBytes = PhotoEncoder.estimatedBytes(for: sample, settings: settings)
            }
            return
        }

        let rendered = await Task.detached(priority: .userInitiated) { () -> (UIImage?, Int)? in
            guard let encoded = try? PhotoEncoder.encode(data, settings: settings) else { return nil }
            return (PhotoEncoder.previewImage(from: encoded, maxPixelSize: Self.previewPixels), encoded.count)
        }.value
        guard !Task.isCancelled, let (image, stillBytes) = rendered else { return }

        let motion = settings.keepsLive ? sample.pairedVideoBytes : 0
        let predicted = PhotoEncoder.estimatedBytes(for: sample, settings: PhotoCompressionSettings(
            quality: settings.quality, maxLongSide: settings.maxLongSide, keepsLive: false
        ))
        withAnimation(DS.Motion.standard) {
            previewCompressed = image
            previewBytes = Int64(stillBytes) + motion
            if predicted > 0 {
                calibration[sample.format] = min(max(Double(stillBytes) / Double(predicted), 0.4), 2.5)
            }
        }
    }

    nonisolated private static let previewPixels = 2400

    // MARK: Run

    enum Phase: Equatable { case setup, running, replacing, finished }
    enum Outcome: Equatable { case none, replaced, declined, failed(String), cancelled }

    private(set) var phase: Phase = .setup
    private(set) var jobs: [PhotoJob] = []
    private(set) var outcome: Outcome = .none
    private(set) var isCancelling = false
    /// The current / last run only drops Live Photo motion.
    private(set) var runRemovesLive = false
    /// What this run does, in the genitive — for whoever waits behind it.
    private var runTitle: String { runRemovesLive ? String(localized: "Live Photo processing") : String(localized: "photo compression") }
    /// Still in line behind another heavy job: what it waits for («сжатия видео»).
    var waitingBehind: String? { HeavyWork.shared.waitingBehind(self) }
    var toast: DSToastMessage?

    private var runTask: Task<Void, Never>?
    /// Screen on, background time, and a "come back" reminder while the run lasts.
    @ObservationIgnored private let keepAlive = ForegroundWork(name: "Compress photos")
    private var workDirectory: URL?
    /// False when the photos were handed over by another screen (see `prepare(with:)`).
    private(set) var ownsLibrary = true

    var overallProgress: Double {
        guard !jobs.isEmpty else { return 0 }
        return jobs.reduce(0) { $0 + $1.progress } / Double(jobs.count)
    }

    var currentJob: PhotoJob? { jobs.first(where: \.isActive) ?? jobs.first { $0.state == .waiting } }
    var finishedCount: Int { jobs.filter { $0.progress >= 1 }.count }
    var savedBytes: Int64 { jobs.reduce(0) { $0 + $1.savedBytes } }
    var readyJobs: [PhotoJob] { jobs.filter { if case .ready = $0.state { true } else { false } } }
    var replacedJobs: [PhotoJob] { jobs.filter { if case .replaced = $0.state { true } else { false } } }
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
        if photos.isEmpty { libraryState = .loading }
        let fetched = await Task.detached(priority: .userInitiated) { [weak self] in
            PhotoLibraryScan.fetchPhotos { done, total in
                Task { @MainActor in self?.scanProgress = (done, total) }
            }
        }.value
        // Biggest win first: that's the video here, not the whole photo.
        photos = goal == .removeLive
            ? fetched.filter { $0.liveSavings > 0 }.sorted { $0.liveSavings > $1.liveSavings }
            : fetched
        selection.formIntersection(Set(photos.map(\.id)))
        if !availableFilters.contains(filter) { filter = .all }
        libraryState = photos.isEmpty ? .empty : .ready
    }

    func toggle(_ photo: LibraryPhoto) {
        if selection.contains(photo.id) {
            selection.remove(photo.id)
        } else {
            selection.insert(photo.id)
        }
    }

    func toggleSelectAll() {
        let ids = Set(visiblePhotos.map(\.id))
        if allVisibleSelected {
            selection.subtract(ids)
        } else {
            selection.formUnion(ids)
        }
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func openPhotosApp() {
        guard let url = URL(string: "photos-redirect://") else { return }
        UIApplication.shared.open(url)
    }

    /// Opens the flow for photos picked on another screen (e.g. «Свайп фото»).
    func prepare(with photos: [LibraryPhoto]) {
        guard phase != .running, phase != .replacing else { return }
        isEstimateReady = false
        ownsLibrary = false
        self.photos = photos
        selection = Set(photos.map(\.id))
        filter = .all
        libraryState = photos.isEmpty ? .empty : .ready
        prepareSetup()
    }

    /// Fresh setup step for a new selection.
    func prepareSetup() {
        guard phase != .running, phase != .replacing else { return }
        isEstimateReady = false
        phase = .setup
        jobs = []
        outcome = .none
        sampleIndex = 0
        if !availablePresets.contains(preset) { preset = availablePresets[0] }
        if sampleData?.id != sample?.id { resetPreview() }
    }

    // MARK: - Run actions

    func start() {
        guard phase == .setup, !selection.isEmpty else { return }
        cleanUpFiles()
        let directory = FileManager.default.temporaryDirectory.appending(path: "photo-compress-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        workDirectory = directory

        let settings = settings
        runRemovesLive = settings.removesLiveOnly
        // Plain photos have nothing to drop — leave them out of the run.
        let photos = runRemovesLive ? selectedPhotos.filter(\.isLive) : selectedPhotos
        guard !photos.isEmpty else { return }
        jobs = photos.map { PhotoJob(photo: $0) }
        isCancelling = false
        outcome = .none
        phase = .running
        DSHaptics.shared.play(.deal)

        keepAlive.begin(reminderTitle: runRemovesLive ? String(localized: "Removing Live is paused") : String(localized: "Photo compression is paused"))
        // Leaving the screen doesn't stop the run: the snackbar follows it.
        BackgroundJobs.shared.track(self)
        runTask = Task { [weak self] in
            await self?.run(settings: settings, in: directory)
        }
    }

    func cancel() {
        guard phase == .running else { return }
        isCancelling = true
        runTask?.cancel()
    }

    /// Shows the system prompt again after it was declined.
    func retryReplace() {
        guard phase == .finished, outcome == .declined, !readyJobs.isEmpty else { return }
        runTask = Task { [weak self] in await self?.commit() }
    }

    /// Leaving the result screen: drop temp files and refresh the library.
    func finish() {
        BackgroundJobs.shared.release(self)
        selection = []
        resetPreview()
        calibration = [:]
        cleanUpFiles()
        guard ownsLibrary else { return }
        Task { await reload() }
    }

    // MARK: - Pipeline

    private func run(settings: PhotoCompressionSettings, in directory: URL) async {
        defer { keepAlive.end() }

        // Another compression or a scan may be running: this one waits its turn.
        // The library swap below only shows a system prompt — it doesn't need the turn.
        await HeavyWork.shared.perform(.job, for: self, title: runTitle) { [self] in
            for index in jobs.indices {
                if Task.isCancelled { break }
                await process(index, settings: settings, in: directory)
            }
        }

        if Task.isCancelled || isCancelling {
            // Nothing has touched the library yet — drop everything.
            for i in jobs.indices where jobs[i].state != .skipped {
                if case .failed = jobs[i].state { continue }
                jobs[i].state = .cancelled
            }
            cleanUpFiles()
            runTask = nil
            DSHaptics.shared.play(.tap)
            outcome = .cancelled
            withAnimation(DS.Motion.entrance) { phase = .finished }
            return
        }

        runTask = nil
        if readyJobs.isEmpty {
            DSHaptics.shared.play(.tap)
            withAnimation(DS.Motion.entrance) { phase = .finished }
        } else {
            await commit()
        }
    }

    private func process(_ index: Int, settings: PhotoCompressionSettings, in directory: URL) async {
        if settings.removesLiveOnly {
            await removeLive(index, in: directory)
            return
        }
        let photo = jobs[index].photo
        do {
            jobs[index].state = .downloading(0)
            let data = try await PhotoEncoder.imageData(for: photo.asset) { [weak self] progress in
                Task { @MainActor in self?.update(index, ifDownloading: progress) }
            }
            try Task.checkCancellation()

            jobs[index].state = .compressing
            let encoded = try await Task.detached(priority: .userInitiated) {
                try PhotoEncoder.encode(data, settings: settings)
            }.value
            try Task.checkCancellation()

            let keepsMotion = settings.keepsLive && photo.isLive
            let newBytes = Int64(encoded.count) + (keepsMotion ? photo.pairedVideoBytes : 0)
            guard PhotoEncoder.isWorthReplacing(original: photo.bytes, with: newBytes) else {
                jobs[index].state = .skipped
                return
            }

            let stillURL = directory.appending(path: "\(index).heic")
            try encoded.write(to: stillURL)
            jobs[index].stillURL = stillURL
            jobs[index].filename = PhotoReplacer.heicFilename(from: photo.originalFilename)

            if keepsMotion {
                let videoURL = directory.appending(path: "\(index).mov")
                try await PhotoEncoder.exportPairedVideo(of: photo.asset, to: videoURL)
                jobs[index].videoURL = videoURL
            }

            jobs[index].outputMegapixels = settings.outputMegapixels(for: photo)
            withAnimation(DS.Motion.standard) { jobs[index].state = .ready(newBytes: newBytes) }
            DSHaptics.shared.play(.tap)
        } catch {
            if Task.isCancelled || error is CancellationError {
                jobs[index].state = .cancelled
            } else {
                jobs[index].state = .failed((error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn't compress"))
            }
        }
    }

    /// Copies the still as is and leaves the motion behind.
    private func removeLive(_ index: Int, in directory: URL) async {
        let photo = jobs[index].photo
        do {
            jobs[index].state = .downloading(0)
            let stillURL = try await PhotoEncoder.exportStill(of: photo.asset, named: "\(index)", in: directory) { [weak self] progress in
                Task { @MainActor in self?.update(index, ifDownloading: progress) }
            }
            try Task.checkCancellation()

            let fileBytes = (try? stillURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? photo.imageBytes
            guard fileBytes > 0, fileBytes < photo.bytes else {
                try? FileManager.default.removeItem(at: stillURL)
                jobs[index].state = .skipped
                return
            }

            jobs[index].stillURL = stillURL
            jobs[index].filename = PhotoReplacer.filename(from: photo.originalFilename, extension: stillURL.pathExtension)
            jobs[index].outputMegapixels = photo.megapixels
            withAnimation(DS.Motion.standard) { jobs[index].state = .ready(newBytes: fileBytes) }
            DSHaptics.shared.play(.tap)
        } catch {
            if Task.isCancelled || error is CancellationError {
                jobs[index].state = .cancelled
            } else {
                jobs[index].state = .failed((error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn't remove Live"))
            }
        }
    }

    /// Puts every compressed copy in its original's place — one system prompt.
    private func commit() async {
        withAnimation(DS.Motion.standard) { phase = .replacing }

        var result = await replace(readyJobs)
        // A Live Photo the library refuses to pair would sink the whole batch:
        // retry once without them so the rest still gets replaced.
        if case .failed = result, readyJobs.contains(where: { $0.videoURL != nil }) {
            for i in jobs.indices where jobs[i].videoURL != nil {
                if case .ready = jobs[i].state { jobs[i].state = .failed(PhotoCompressionError.livePhoto.errorDescription ?? "") }
            }
            if !readyJobs.isEmpty { result = await replace(readyJobs) }
        }

        outcome = result
        if result == .replaced {
            for i in jobs.indices {
                if case .ready(let bytes) = jobs[i].state { jobs[i].state = .replaced(newBytes: bytes) }
            }
            cleanUpFiles()
            CleanupProgress.record(replacedJobs.reduce(0) { $0 + $1.savedBytes }, source: .compression)
            // Free compressions pay only for photos that really got replaced.
            CompressCredits.shared.spend(replacedJobs.count)
        }
        DSHaptics.shared.play(result == .replaced && savedBytes > 0 ? .save : .tap)
        runTask = nil
        withAnimation(DS.Motion.entrance) { phase = .finished }
    }

    private func replace(_ jobs: [PhotoJob]) async -> Outcome {
        let items = jobs.compactMap { job -> PhotoReplacement? in
            guard let stillURL = job.stillURL else { return nil }
            return PhotoReplacement(
                original: job.photo.asset,
                stillURL: stillURL,
                videoURL: job.videoURL,
                filename: job.filename
            )
        }
        do {
            return try await PhotoReplacer.replace(items) == .replaced ? .replaced : .declined
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func update(_ index: Int, ifDownloading progress: Double) {
        guard jobs.indices.contains(index), case .downloading = jobs[index].state else { return }
        jobs[index].state = .downloading(progress)
    }

    private func cleanUpFiles() {
        guard let workDirectory else { return }
        try? FileManager.default.removeItem(at: workDirectory)
        self.workDirectory = nil
    }
}

// MARK: - Background job

extension PhotoCompressViewModel: BackgroundJob {
    /// The run is going: leaving the screen hands it to the snackbar.
    var isBusy: Bool { phase == .running || phase == .replacing }

    var jobMode: AppMode { runRemovesLive ? .livePhotos : goal.mode }
    var keepsResult: Bool { true }

    var jobStatus: BackgroundJobStatus? {
        switch phase {
        case .setup:
            return nil
        case .running:
            if !isCancelling, let waitingBehind {
                return BackgroundJobStatus(
                    title: runRemovesLive ? String(localized: "Removing Live is queued") : String(localized: "Photo compression is queued"),
                    detail: String(localized: "Starts after \(waitingBehind)"),
                    progress: 0,
                    isQueued: true
                )
            }
            let saved = savedBytes > 0 ? " · −\(DS.Format.bytes(savedBytes))" : ""
            let title = runRemovesLive ? String(localized: "Removing Live") : String(localized: "Compressing photos")
            return BackgroundJobStatus(
                title: isCancelling ? String(localized: "Stopping…") : title,
                detail: String(localized: "\(min(finishedCount + 1, jobs.count)) of \(jobs.count)") + saved,
                progress: overallProgress,
                canCancel: !isCancelling
            )
        case .replacing:
            return BackgroundJobStatus(
                title: String(localized: "Confirm the replacement"),
                detail: String(localized: "The originals will go to Recently Deleted"),
                progress: overallProgress,
                canCancel: false
            )
        case .finished:
            switch outcome {
            case .cancelled:
                return nil
            case .declined:
                return BackgroundJobStatus(title: String(localized: "Replacement not confirmed"), detail: String(localized: "Open to try again"), progress: nil)
            case .failed:
                return BackgroundJobStatus(title: String(localized: "Couldn't replace"), detail: String(localized: "See the details"), progress: nil)
            case .none, .replaced:
                return BackgroundJobStatus(
                    title: finishedTitle,
                    detail: savedBytes > 0 ? String(localized: "Saved \(DS.Format.bytes(savedBytes))") : String(localized: "See the result"),
                    progress: nil
                )
            }
        }
    }

    private var finishedTitle: String {
        if runRemovesLive { return savedBytes > 0 ? String(localized: "Live removed") : String(localized: "Done") }
        return savedBytes > 0 ? String(localized: "Photos compressed") : String(localized: "Compression finished")
    }

    func cancelJob() { cancel() }
}
