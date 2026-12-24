import SwiftUI

/// App-wide bottom snackbar for a job whose screen was left: progress ring, what's going on,
/// «×» to stop it. Tapping it goes back to the job. Once the job is over it says so
/// with «Открыть».
struct BackgroundJobHost: View {
    private let jobs = BackgroundJobs.shared

    var body: some View {
        // Reads progress here, not in the root view, so ticks redraw only the bar.
        ZStack {
            if let job = jobs.offScreen, let status = job.jobStatus {
                BackgroundJobBar(job: job, status: status)
                    .id(ObjectIdentifier(job))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: jobs.offScreen.map { ObjectIdentifier($0) })
    }
}

extension View {
    /// A compression or scan left mid-way keeps going in a bar at the bottom of this screen.
    /// Applied outside the screen's own bottom bars, so they sit above it.
    func backgroundJobBar() -> some View {
        safeAreaBar(edge: .bottom, spacing: 0) { BackgroundJobHost() }
    }
}

struct BackgroundJobBar: View {
    let job: any BackgroundJob
    let status: BackgroundJobStatus

    @State private var confirmsCancel = false

    private var mode: AppMode { job.jobMode }

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            ring

            VStack(alignment: .leading, spacing: 1) {
                Text(status.title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .contentTransition(.opacity)
                Text(status.detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.snappy, value: status)

            if status.isFinished {
                Text("Open")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(mode.tint)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }

            if status.isFinished || status.canCancel {
                closeButton
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, status.isFinished || status.canCancel ? 8 : DS.Spacing.m)
        .padding(.vertical, 8)
        // Floats over tiles and photos: a solid surface and a firm outline keep it apart.
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.stroke, lineWidth: DS.Line.hairline))
        .contentShape(.capsule)
        .onTapGesture(perform: open)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
        .animation(DS.Motion.standard, value: status.isFinished)
        .sensoryFeedback(.success, trigger: status.isFinished) { _, isFinished in isFinished }
        .confirmationDialog(cancelTitle, isPresented: $confirmsCancel, titleVisibility: .visible) {
            Button("Stop", role: .destructive) {
                DSHaptics.shared.play(.tap)
                BackgroundJobs.shared.cancel(job)
            }
            Button("Continue", role: .cancel) {}
        } message: {
            Text(cancelMessage)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(status.isFinished ? Text("Open the result") : Text("Go back to the screen"))
        .accessibilityAction(named: status.isFinished ? Text("Dismiss") : Text("Stop")) { close() }
    }

    // MARK: Parts

    private var ring: some View {
        ZStack {
            DSMiniRing(progress: status.progress ?? 1, swatch: mode.swatch, lineWidth: 3.5)
            if let progress = status.progress {
                Text("\(Int((progress * 100).rounded(.down)))")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                    .contentTransition(.numericText(value: progress))
                    .animation(.snappy, value: Int(progress * 100))
            }
        }
        .frame(width: 36, height: 36)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(DS.Palette.surfaceMuted))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.88))
        .accessibilityLabel(status.isFinished ? Text("Dismiss") : Text("Stop"))
    }

    // MARK: Actions

    private func open() {
        DSHaptics.shared.play(.tap)
        BackgroundJobs.shared.open(job)
    }

    private func close() {
        if status.isFinished {
            DSHaptics.shared.play(.tap)
            BackgroundJobs.shared.release(job)
        } else {
            confirmsCancel = true
        }
    }

    private var cancelTitle: String {
        switch mode {
        case .compressPhotos, .compressVideos: String(localized: "Stop compressing?")
        case .livePhotos: String(localized: "Stop removing Live?")
        default: String(localized: "Stop searching?")
        }
    }

    private var cancelMessage: String {
        switch mode {
        case .compressPhotos: String(localized: "Your library won't change, and the compressed copies will be discarded")
        case .livePhotos: String(localized: "Your library won't change, and the copies without Live will be discarded")
        case .compressVideos: String(localized: "Videos already compressed will stay, the rest won't change")
        default: String(localized: "Next time, the search will start over")
        }
    }
}

/// A compression run opened again from the snackbar, over whatever screen is up.
struct ReopenedJobScreen: View {
    let job: any BackgroundJob
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            flow
                .toolbar {
                    // The result closes with its own «Готово»; mid-run this just hides it again.
                    if job.jobStatus?.isFinished != true {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "chevron.down")
                                    .fontWeight(.semibold)
                            }
                            .accessibilityLabel("Minimize")
                        }
                    }
                }
        }
        .tint(DS.Palette.accentInk)
    }

    @ViewBuilder
    private var flow: some View {
        if let model = job as? VideoCompressViewModel {
            CompressFlowScreen(viewModel: model)
        } else if let model = job as? PhotoCompressViewModel {
            PhotoCompressFlowScreen(viewModel: model)
        }
    }
}
