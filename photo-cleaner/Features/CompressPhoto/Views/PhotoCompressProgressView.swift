import SwiftUI

/// Live progress, read top to bottom: what's running and how far, the queue as a list,
/// then «посвайпайте, пока ждёте». Cancel sits in the navigation bar.
/// After compressing, the header holds while the system asks to confirm the swap.
struct PhotoCompressProgressView: View {
    let viewModel: PhotoCompressViewModel

    @Environment(\.scenePhase) private var scenePhase
    @State private var leftApp = false
    @State private var returns = 0

    var body: some View {
        let isReplacing = viewModel.phase == .replacing
        // The swap waits on the system prompt — nothing runs in the background then.
        let showsNotice = !isReplacing && !viewModel.isCancelling

        VStack(spacing: 0) {
            header(isReplacing: isReplacing)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.m)

            jobList
                .padding(.top, DS.Spacing.l)

            VStack(spacing: DS.Spacing.s) {
                if showsNotice {
                    // Long runs: no need to watch the list — go swipe videos meanwhile
                    // (not photos: the ones being compressed must stay put).
                    SwipeWhileWaitingCard(mode: .swipeVideos, isCompressing: !viewModel.runRemovesLive)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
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
                    .disabled(viewModel.isCancelling || isReplacing)
            }
        }
        .animation(DS.Motion.standard, value: showsNotice)
        .onChange(of: scenePhase) { _, phase in
            // Back from the background mid-run: point at the hint once.
            if phase == .background {
                leftApp = true
            } else if phase == .active, leftApp {
                leftApp = false
                ForegroundWork.clearReminder()
                if viewModel.phase == .running { returns += 1 }
            }
        }
    }

    // MARK: Header

    private func header(isReplacing: Bool) -> some View {
        let progress = viewModel.overallProgress
        let position = min(viewModel.finishedCount + 1, viewModel.jobs.count)
        let status = statusLine(isReplacing: isReplacing)

        return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(spacing: 0) {
                Text(title(isReplacing: isReplacing))
                    .contentTransition(.opacity)
                if !isReplacing {
                    Text(verbatim: " · ")
                    Text("\(position) of \(viewModel.jobs.count)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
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

            Text(status)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .padding(.top, DS.Spacing.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(DS.Motion.standard, value: progress)
        .animation(.easeInOut(duration: 0.2), value: status)
        .accessibilityElement(children: .combine)
    }

    private func title(isReplacing: Bool) -> String {
        if viewModel.isCancelling { return String(localized: "Stopping…") }
        if isReplacing { return String(localized: "Putting them back") }
        if viewModel.waitingBehind != nil { return String(localized: "Queued") }
        return viewModel.runRemovesLive ? String(localized: "Removing Live") : String(localized: "Compressing photos")
    }

    /// One line about the whole run. What each photo is doing lives in its row.
    private func statusLine(isReplacing: Bool) -> String {
        if isReplacing {
            return viewModel.runRemovesLive
                ? String(localized: "Confirm the replacement. The originals go to Recently Deleted, and the photos without Live take their place")
                : String(localized: "Confirm the replacement. The originals go to Recently Deleted, and the compressed photos take their place")
        }
        // Two heavy jobs at once would overheat the phone: this one starts after the other.
        if let waiting = viewModel.waitingBehind { return String(localized: "Starts after \(waiting) so your phone doesn't overheat") }
        if viewModel.savedBytes > 0 { return String(localized: "Saving \(DS.Format.bytes(viewModel.savedBytes))") }
        return String(localized: "Your library won't change until you confirm the replacement")
    }

    // MARK: List

    private var jobList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: DS.Spacing.s) {
                    ForEach(viewModel.jobs) { job in
                        PhotoJobRow(job: job)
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
