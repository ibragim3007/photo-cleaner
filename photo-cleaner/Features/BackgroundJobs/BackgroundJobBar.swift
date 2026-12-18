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
        safeAreaInset(edge: .bottom, spacing: 0) { BackgroundJobHost() }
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
                Text("Открыть")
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
        // Floats over bright tiles and photos: a near-solid fill keeps the text readable.
        .background(Capsule().fill(DS.Palette.background.opacity(0.72)))
        .glassEffect(.regular.interactive(), in: .capsule)
        .dsGlow(color: mode.swatch.glow.opacity(0.18), radius: 14, y: 6)
        .contentShape(.capsule)
        .onTapGesture(perform: open)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
        .animation(DS.Motion.standard, value: status.isFinished)
        .sensoryFeedback(.success, trigger: status.isFinished) { _, isFinished in isFinished }
        .confirmationDialog(cancelTitle, isPresented: $confirmsCancel, titleVisibility: .visible) {
            Button("Остановить", role: .destructive) {
                DSHaptics.shared.play(.tap)
                BackgroundJobs.shared.cancel(job)
            }
            Button("Продолжить", role: .cancel) {}
        } message: {
            Text(cancelMessage)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(status.isFinished ? "Открыть результат" : "Вернуться к экрану")
        .accessibilityAction(named: status.isFinished ? "Скрыть" : "Остановить") { close() }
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
                .background(Circle().fill(DS.Palette.textTertiary.opacity(0.16)))
                .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.88))
        .accessibilityLabel(status.isFinished ? "Скрыть" : "Остановить")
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
        case .compressPhotos, .compressVideos: "Остановить сжатие?"
        default: "Остановить поиск?"
        }
    }

    private var cancelMessage: String {
        switch mode {
        case .compressPhotos: "Медиатека не изменится — сжатые копии пропадут"
        case .compressVideos: "Уже сжатые видео останутся, остальные — без изменений"
        default: "В следующий раз поиск начнётся заново"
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
                            .accessibilityLabel("Свернуть")
                        }
                    }
                }
        }
        .tint(DS.Palette.accent)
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
