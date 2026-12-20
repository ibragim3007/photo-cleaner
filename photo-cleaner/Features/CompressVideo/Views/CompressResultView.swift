import SwiftUI

/// Summary after a run: how much was saved, per-video results,
/// and the choice to remove the originals.
struct CompressResultView: View {
    let viewModel: VideoCompressViewModel
    let onDone: () -> Void

    /// Video the before/after comparison opens on.
    @State private var comparing: CompareStart?

    private struct CompareStart: Identifiable {
        let id: String
    }

    var body: some View {
        let saved = viewModel.savedBytes
        let doneCount = viewModel.doneJobs.count
        let comparable = viewModel.comparableJobs

        ScrollView {
            VStack(spacing: DS.Spacing.xl) {
                ModeIllustration(mode: .compressVideos, size: 132, showsSparkles: saved > 0)
                    .padding(DS.Spacing.l)
                    .dsTile(AppMode.compressVideos.swatch, radius: DS.Radius.xl)
                    .padding(.top, DS.Spacing.l)
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text(title(saved: saved))
                        .dsFont(DS.Typography.display)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(saved > 0 ? DS.Palette.accentInk : DS.Palette.textPrimary)
                        .contentTransition(.numericText())
                    Text(summary)
                        .dsFont(DS.Typography.callout)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .dsAppear(index: 1)

                if let first = comparable.first {
                    Button {
                        open(first)
                    } label: {
                        VideoCompareTeaser(job: first, count: comparable.count)
                    }
                    .buttonStyle(.dsPressable)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                    .dsAppear(index: 2)
                }

                if !viewModel.jobs.isEmpty {
                    VStack(spacing: DS.Spacing.s) {
                        ForEach(viewModel.jobs) { job in
                            if !viewModel.originalsDeleted, job.canCompare {
                                Button {
                                    open(job)
                                } label: {
                                    CompressJobRow(job: job, opensComparison: true)
                                }
                                .buttonStyle(.dsPressable)
                            } else {
                                CompressJobRow(job: job)
                            }
                        }
                    }
                    .padding(DS.Spacing.m)
                    .dsSurface()
                    .dsAppear(index: 3)
                }

                if doneCount > 0 {
                    HStack(alignment: .top, spacing: DS.Spacing.s) {
                        DSGlyphView(glyph: .shield, size: 20, color: DS.Swatch.keep.ink)
                        Text(viewModel.originalsDeleted
                             ? "The originals are in Recently Deleted. You can restore them within 30 days."
                             : "The compressed copies are already in your library. Space will be freed once you delete the originals.")
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.opacity)
                    }
                    .padding(.horizontal, DS.Spacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dsAppear(index: 4)
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: DS.Spacing.s) {
                if doneCount > 0, !viewModel.originalsDeleted {
                    Button {
                        Task { await viewModel.deleteOriginals() }
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            if viewModel.isDeletingOriginals {
                                ProgressView().tint(DS.Swatch.delete.onFill)
                            }
                            Text("Delete Originals · \(DS.Format.bytes(viewModel.doneJobs.reduce(0) { $0 + $1.video.bytes }))")
                        }
                    }
                    .buttonStyle(.dsDestructive)
                    .disabled(viewModel.isDeletingOriginals)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Button(doneCount > 0 && !viewModel.originalsDeleted ? "Keep Originals" : "Done", action: onDone)
                    .buttonStyle(.dsSecondary)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xs)
            .animation(DS.Motion.standard, value: viewModel.originalsDeleted)
        }
        .animation(DS.Motion.standard, value: viewModel.originalsDeleted)
        .fullScreenCover(item: $comparing) { start in
            VideoCompareScreen(
                pairs: viewModel.comparableJobs.compactMap(VideoComparePair.init(job:)),
                startID: start.id
            )
        }
    }

    private func open(_ job: CompressJob) {
        DSHaptics.shared.play(.tap)
        comparing = CompareStart(id: job.id)
    }

    private func title(saved: Int64) -> String {
        if saved > 0 {
            return viewModel.originalsDeleted ? String(localized: "\(DS.Format.bytes(saved)) freed") : "−\(DS.Format.bytes(saved))"
        }
        if viewModel.jobs.allSatisfy({ $0.state == .cancelled }) { return String(localized: "Cancelled") }
        return viewModel.failedCount > 0 ? String(localized: "Didn't work") : String(localized: "Already optimal")
    }

    private var summary: String {
        var parts: [String] = []
        let done = viewModel.doneJobs.count
        if done > 0 { parts.append(String(localized: "\(done) videos compressed")) }
        if viewModel.skippedCount > 0 { parts.append(String(localized: "\(viewModel.skippedCount) already optimal")) }
        if viewModel.failedCount > 0 { parts.append(String(localized: "\(viewModel.failedCount) failed")) }
        let cancelled = viewModel.jobs.filter { $0.state == .cancelled }.count
        if cancelled > 0 { parts.append(String(localized: "\(cancelled) cancelled")) }
        if parts.isEmpty { return String(localized: "Your videos are already compressed efficiently. Nothing to do") }
        if cancelled == viewModel.jobs.count { return String(localized: "Nothing changed. All videos are still there") }
        let text = parts.joined(separator: " · ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
