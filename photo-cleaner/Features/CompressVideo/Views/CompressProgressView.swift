import SwiftUI

/// Live progress: big ring around the current video, a strip of every job and cancel.
struct CompressProgressView: View {
    let viewModel: VideoCompressViewModel

    @Environment(\.scenePhase) private var scenePhase
    @State private var leftApp = false
    @State private var returns = 0

    var body: some View {
        let progress = viewModel.overallProgress
        let current = viewModel.currentJob

        // Tighter than before: the «посвайпайте» card needs the room.
        VStack(spacing: DS.Spacing.l) {
            DSKeepOpenNotice(
                message: String(localized: "Compression only runs while the app is open. The screen won't lock on its own"),
                swatch: .ocean,
                isActive: !viewModel.isCancelling,
                nudge: returns
            )
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.xs)
            .opacity(viewModel.isCancelling ? 0 : 1)
            .animation(DS.Motion.standard, value: viewModel.isCancelling)

            Spacer(minLength: 0)

            DSProgressRing(progress: progress, swatch: .ocean, lineWidth: 16, isActive: !viewModel.isCancelling) {
                ZStack {
                    if let current {
                        VideoThumbnail(asset: current.video.asset, pixelSide: 500)
                            .id(current.id)
                            .transition(.opacity.combined(with: .scale(scale: 1.1)))
                    }
                    // Flat scrim keeps the percentage readable over any frame.
                    Circle().fill(DS.Palette.scrim)

                    VStack(spacing: 2) {
                        Text("\(Int((progress * 100).rounded(.down)))%")
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: progress))
                        Text("\(min(viewModel.finishedCount + 1, viewModel.jobs.count)) of \(viewModel.jobs.count)")
                            .dsFont(DS.Typography.caption)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .opacity(0.85)
                    }
                    .foregroundStyle(DS.Palette.textOnColor)
                }
                .clipShape(Circle())
                .animation(DS.Motion.standard, value: current?.id)
            }
            .frame(width: 204, height: 204)

            VStack(spacing: DS.Spacing.xs) {
                Text(viewModel.isCancelling ? "Stopping…" : viewModel.waitingBehind != nil ? "Queued" : "Compressing videos")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .contentTransition(.opacity)
                Text(statusLine(for: current))
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                    .padding(.horizontal, DS.Spacing.xl)
            }
            .animation(.easeInOut(duration: 0.2), value: statusLine(for: current))

            HStack(spacing: DS.Spacing.xs) {
                DSGlyphView(glyph: .feather, size: 16, color: DS.Swatch.keep.ink)
                let saved = Text(DS.Format.bytes(viewModel.savedBytes))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fontWeight(.semibold)
                Text("Already saved \(saved)")
                    .foregroundStyle(DS.Palette.textSecondary)
                }
                .dsFont(DS.Typography.callout)
                .monospacedDigit()
                .padding(.horizontal, DS.Spacing.m)
                .padding(.vertical, DS.Spacing.xs)
                .background(Capsule().fill(DS.Palette.surface))
                .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
                // Space stays reserved so the ring doesn't jump when the pill appears.
                .opacity(viewModel.savedBytes > 0 ? 1 : 0)
                .scaleEffect(viewModel.savedBytes > 0 ? 1 : 0.8)

            Spacer(minLength: DS.Spacing.xs)

            // Long runs: no need to watch the ring — go swipe photos meanwhile.
            if !viewModel.isCancelling {
                SwipeWhileWaitingCard(mode: .swipePhotos)
                    .padding(.horizontal, DS.Spacing.screen)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            jobStrip

            Button("Cancel") { viewModel.cancel() }
                .buttonStyle(.dsSecondary)
                .disabled(viewModel.isCancelling)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xs)
        }
        .animation(DS.Motion.standard, value: viewModel.savedBytes > 0)
        .animation(DS.Motion.standard, value: viewModel.isCancelling)
        .onChange(of: scenePhase) { _, phase in
            // Back from the background mid-run: point at the notice once.
            if phase == .background {
                leftApp = true
            } else if phase == .active, leftApp {
                leftApp = false
                ForegroundWork.clearReminder()
                returns += 1
            }
        }
    }

    private func statusLine(for job: CompressJob?) -> String {
        // Two heavy jobs at once would overheat the phone: this one starts after the other.
        if let waiting = viewModel.waitingBehind { return String(localized: "Starts after \(waiting) so your phone doesn't overheat") }
        return switch job?.state {
        case .downloading(let p) where p > 0: String(localized: "Downloading from iCloud · \(Int(p * 100))%")
        case .downloading: String(localized: "Preparing videos…")
        case .saving: String(localized: "Saving to your library…")
        default: String(localized: "Copies are saved next to the originals")
        }
    }

    // MARK: Strip

    private var jobStrip: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: DS.Spacing.xs) {
                        ForEach(viewModel.jobs) { job in
                            JobChip(job: job)
                                .id(job.id)
                        }
                    }
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.vertical, DS.Spacing.xxs)
                    // Few videos sit centered; many scroll.
                    .frame(minWidth: geo.size.width)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .onChange(of: viewModel.currentJob?.id) { _, id in
                    guard let id else { return }
                    withAnimation(DS.Motion.standard) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .frame(height: 72)
    }
}

/// Small thumbnail with a state overlay: waiting (dim), active (mini ring), done, skipped, failed.
private struct JobChip: View {
    let job: CompressJob

    var body: some View {
        VideoThumbnail(asset: job.video.asset, pixelSide: 180)
            .frame(width: 56, height: 64)
            .overlay { overlay }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(DS.Palette.accent, lineWidth: DS.Line.emphasis)
                    .opacity(job.isActive ? 1 : 0)
            }
            .scaleEffect(job.isActive ? 1.06 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: job.state)
    }

    @ViewBuilder
    private var overlay: some View {
        switch job.state {
        case .waiting:
            DS.Palette.scrim
        case .downloading, .compressing, .saving:
            ZStack {
                DS.Palette.scrim
                Circle()
                    .stroke(DS.Palette.stroke, lineWidth: 3)
                    .frame(width: 26, height: 26)
                Circle()
                    .trim(from: 0, to: max(0.02, job.progress))
                    .stroke(DS.Palette.textOnColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 26, height: 26)
                    .animation(.smooth, value: job.progress)
            }
        case .done:
            ZStack {
                DS.Palette.scrim
                DSSelectionCheck(isOn: true, swatch: .keep, size: 24)
            }
            .transition(.opacity)
        case .skipped:
            ZStack {
                DS.Palette.scrim
                DSGlyphView(glyph: .sparkle, size: 20, color: DS.Palette.textOnColor)
            }
        case .failed:
            ZStack {
                DS.Palette.scrim
                Image(systemName: "exclamationmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(DS.Swatch.delete.onFill)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(DS.Swatch.delete.fill))
            }
        case .cancelled:
            ZStack {
                DS.Palette.scrim
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(DS.Palette.textOnColor)
            }
        }
    }
}
