import SwiftUI

/// Live progress, read top to bottom: what's running and how far, the queue as a list,
/// then «посвайпайте, пока ждёте». Cancel sits in the navigation bar.
struct CompressProgressView: View {
    let viewModel: VideoCompressViewModel

    @Environment(\.scenePhase) private var scenePhase
    @State private var leftApp = false
    @State private var returns = 0
    @State private var swipes = DailySwipeQuota.photos

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.m)

            jobList
                .padding(.top, DS.Spacing.l)

            VStack(spacing: DS.Spacing.s) {
                if !viewModel.isCancelling {
                    // Long runs: no need to watch the list — go swipe photos meanwhile.
                    if !swipes.isExhausted {
                        SwipeWhileWaitingCard(mode: .swipePhotos)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                    DSKeepOpenHint(swatch: .ocean, nudge: returns)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.s)
            .padding(.bottom, DS.Spacing.xs)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Cancel") { viewModel.cancel() }
                    .disabled(viewModel.isCancelling)
            }
        }
        .onAppear { swipes.rollOverIfNeeded() }
        .animation(DS.Motion.standard, value: viewModel.isCancelling)
        .onChange(of: scenePhase) { _, phase in
            // Back from the background mid-run: point at the hint once.
            if phase == .background {
                leftApp = true
            } else if phase == .active, leftApp {
                swipes.rollOverIfNeeded()
                leftApp = false
                ForegroundWork.clearReminder()
                returns += 1
            }
        }
    }

    // MARK: Header

    private var header: some View {
        let progress = viewModel.overallProgress
        let position = min(viewModel.finishedCount + 1, viewModel.jobs.count)

        return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(spacing: 0) {
                Text(title)
                    .contentTransition(.opacity)
                Text(verbatim: " · ")
                Text("\(position) of \(viewModel.jobs.count)")
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .dsFont(DS.Typography.callout)
            .foregroundStyle(DS.Palette.textSecondary)
            .lineLimit(1)

            Text("\(Int((progress * 100).rounded(.down)))%")
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.numericText(value: progress))

            DSLinearProgress(progress: progress)
                .padding(.top, DS.Spacing.xxs)

            Text(statusLine)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .padding(.top, DS.Spacing.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(DS.Motion.standard, value: progress)
        .animation(.easeInOut(duration: 0.2), value: statusLine)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if viewModel.isCancelling { return String(localized: "Stopping…") }
        if viewModel.waitingBehind != nil { return String(localized: "Queued") }
        return String(localized: "Compressing videos")
    }

    /// One line about the whole run. What each video is doing lives in its row.
    private var statusLine: String {
        // Two heavy jobs at once would overheat the phone: this one starts after the other.
        if let waiting = viewModel.waitingBehind { return String(localized: "Starts after \(waiting) so your phone doesn't overheat") }
        if viewModel.savedBytes > 0 { return String(localized: "The copies are \(DS.Format.bytes(viewModel.savedBytes)) lighter so far") }
        return String(localized: "Copies are saved next to the originals")
    }

    // MARK: List

    private var jobList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: DS.Spacing.s) {
                    ForEach(viewModel.jobs) { job in
                        // One video: the big number above is its progress too.
                        CompressJobRow(job: job, showsPercent: viewModel.jobs.count > 1)
                            // The queue waits in grey; the running one and the finished stay full.
                            .opacity(job.state == .waiting ? 0.5 : 1)
                            .animation(DS.Motion.standard, value: job.state == .waiting)
                            .id(job.id)
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.vertical, DS.Spacing.xxs)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onChange(of: viewModel.currentJob?.id) { _, id in
                guard let id else { return }
                withAnimation(DS.Motion.standard) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// Thin capsule bar in the accent color: the run's overall progress under the big number.
struct DSLinearProgress: View {
    let progress: Double
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(DS.Palette.surfaceMuted)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(DS.Palette.accent)
                        .frame(width: max(height, geo.size.width * min(1, max(0, progress))))
                }
        }
        .frame(height: height)
        .animation(.smooth, value: progress)
        .accessibilityHidden(true)
    }
}
