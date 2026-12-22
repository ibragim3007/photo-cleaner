import Observation
import SwiftUI

/// What a long job shows in the snackbar once its own screen is gone.
struct BackgroundJobStatus: Equatable {
    var title: String
    var detail: String
    /// 0…1 while it runs, `nil` once it's over.
    var progress: Double?
    /// The snackbar offers «×» to stop it.
    var canCancel = true
    /// Still waiting for another job to end.
    var isQueued = false

    var isFinished: Bool { progress == nil }
}

/// A long job — compressing, scanning the library — that keeps going after its screen is left.
@MainActor
protocol BackgroundJob: AnyObject {
    /// The mode the job belongs to: its color, and where a finished scan opens.
    var jobMode: AppMode { get }
    /// `nil` when there's nothing to show.
    var jobStatus: BackgroundJobStatus? { get }
    /// The result waits on its own screen (compression: «Готово», deleting originals)
    /// instead of going away once it's been seen.
    var keepsResult: Bool { get }
    func cancelJob()
}

extension BackgroundJob {
    var keepsResult: Bool { false }
}

/// Every job that runs past its screen, and which of them are on screen right now.
/// The app-wide snackbar shows the newest one whose screen is gone, a queued one last.
@MainActor
@Observable
final class BackgroundJobs {
    static let shared = BackgroundJobs()

    /// A compression run to show again in a full-screen cover.
    struct Reopened: Identifiable {
        let job: any BackgroundJob
        var id: ObjectIdentifier { ObjectIdentifier(job) }
    }

    /// Oldest first.
    private(set) var jobs: [any BackgroundJob] = []
    /// How many of each job's own screens are up — a run can be pushed and shown in a cover at once.
    private var screens: [ObjectIdentifier: Int] = [:]

    /// Set by a snackbar tap; the root view presents it.
    var reopened: Reopened?
    /// Set by a snackbar tap on a finished scan; the root view opens the mode.
    var modeToOpen: AppMode?
    /// «Пока ждёте — разберите фото»: the root view swaps the whole stack for this mode.
    var modeToSwitch: AppMode?

    private init() {}

    /// The job the snackbar shows: the newest one with nothing on screen.
    /// A job still in line never hides the one that's running.
    var offScreen: (any BackgroundJob)? {
        let hidden = jobs.filter { screens[ObjectIdentifier($0)] == nil && $0.jobStatus != nil }
        return hidden.last { $0.jobStatus?.isQueued == false } ?? hidden.last
    }

    /// The running or unseen job of a kind, for a screen that should pick it back up.
    func job<Job: BackgroundJob>(_ type: Job.Type, where matches: (Job) -> Bool = { _ in true }) -> Job? {
        jobs.lazy.compactMap { $0 as? Job }.last(where: matches)
    }

    // MARK: Lifecycle

    func track(_ job: any BackgroundJob) {
        guard !jobs.contains(where: { $0 === job }) else { return }
        jobs.append(job)
    }

    func release(_ job: any BackgroundJob) {
        jobs.removeAll { $0 === job }
        if reopened?.job === job { reopened = nil }
    }

    /// The job is over. Seen on its screen — gone; otherwise the snackbar says so for a while.
    func finished(_ job: any BackgroundJob) {
        guard jobs.contains(where: { $0 === job }), !job.keepsResult else { return }
        guard screens[ObjectIdentifier(job)] == nil else {
            release(job)
            return
        }
        Task { [weak self, weak job] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, let job, self.screens[ObjectIdentifier(job)] == nil else { return }
            self.release(job)
        }
    }

    // MARK: Screens

    func appeared(_ job: any BackgroundJob) {
        screens[ObjectIdentifier(job), default: 0] += 1
        // The finished scan is on screen now: nothing left to tell.
        if !job.keepsResult, job.jobStatus?.isFinished == true { release(job) }
    }

    func disappeared(_ job: any BackgroundJob) {
        let key = ObjectIdentifier(job)
        let count = (screens[key] ?? 1) - 1
        screens[key] = count > 0 ? count : nil
    }

    // MARK: Snackbar actions

    func open(_ job: any BackgroundJob) {
        if job.keepsResult {
            reopened = Reopened(job: job)
        } else {
            modeToOpen = job.jobMode
        }
    }

    /// Leaves a job's screen for another mode; the job carries on behind the snackbar.
    func switchTo(_ mode: AppMode) {
        reopened = nil
        modeToSwitch = mode
    }

    func cancel(_ job: any BackgroundJob) {
        job.cancelJob()
        release(job)
    }
}

extension View {
    /// Tells the job center this screen shows `job`, so the snackbar steps aside.
    func showsBackgroundJob(_ job: any BackgroundJob) -> some View {
        onAppear { BackgroundJobs.shared.appeared(job) }
            .onDisappear { BackgroundJobs.shared.disappeared(job) }
    }
}

#if DEBUG
/// `-demoBackgroundJob`: a fake 30-second compression, to see the snackbar without a big library.
@MainActor
@Observable
final class DemoBackgroundJob: BackgroundJob {
    private var progress = 0.0
    private var run: Task<Void, Never>?

    static func startIfRequested() {
        guard CommandLine.arguments.contains("-demoBackgroundJob") else { return }
        let job = DemoBackgroundJob()
        BackgroundJobs.shared.track(job)
        job.run = Task {
            while job.progress < 1, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                job.progress = min(1, job.progress + 0.01)
            }
            if !Task.isCancelled { BackgroundJobs.shared.finished(job) }
        }
    }

    var jobMode: AppMode { .compressVideos }

    var jobStatus: BackgroundJobStatus? {
        guard progress < 1 else {
            return BackgroundJobStatus(title: "Videos compressed", detail: "Saved 1.8 GB", progress: nil)
        }
        let done = Int(progress * 8)
        return BackgroundJobStatus(
            title: "Compressing videos",
            detail: "\(done + 1) of 8 · −\(DS.Format.bytes(Int64(progress * 1_800_000_000)))",
            progress: progress
        )
    }

    func cancelJob() { run?.cancel() }
}
#endif
