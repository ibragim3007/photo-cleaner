import SwiftUI

/// Summary after a run: how much was saved, per-photo results — or, when the
/// swap wasn't confirmed, a way to try again.
struct PhotoCompressResultView: View {
    let viewModel: PhotoCompressViewModel
    let onDone: () -> Void

    var body: some View {
        let isReplaced = viewModel.outcome == .replaced
        let saved = isReplaced ? viewModel.savedBytes : 0

        ScrollView {
            VStack(spacing: DS.Spacing.xl) {
                ModeIllustration(mode: viewModel.jobMode, size: 132)
                    .padding(DS.Spacing.l)
                    .dsTile(viewModel.jobMode.swatch, radius: DS.Radius.xl)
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

                if !viewModel.jobs.isEmpty, viewModel.outcome != .cancelled {
                    LazyVStack(spacing: DS.Spacing.s) {
                        ForEach(viewModel.jobs) { job in
                            PhotoJobRow(job: job)
                        }
                    }
                    .padding(DS.Spacing.m)
                    .dsSurface()
                    .dsAppear(index: 2)
                }

                if let note {
                    HStack(alignment: .top, spacing: DS.Spacing.s) {
                        DSGlyphView(glyph: isReplaced ? .gridSpot : .shield, size: 20, color: DS.Swatch.keep.ink)
                        Text(note)
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, DS.Spacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dsAppear(index: 3)
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .dsBottomBar { actions }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: DS.Spacing.s) {
            switch viewModel.outcome {
            case .declined:
                Button {
                    viewModel.retryReplace()
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        DSGlyphView(glyph: .gridSpot, size: 20, color: DS.Palette.onAccent)
                        Text("Replace \(viewModel.readyJobs.count) photos")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle())
                Button("Don't Replace", action: onDone)
                    .buttonStyle(.dsSecondary)

            case .replaced:
                Button("Done", action: onDone)
                    .buttonStyle(DSPrimaryButtonStyle())
                Button("View in Photos", action: viewModel.openPhotosApp)
                    .buttonStyle(.dsSecondary)

            default:
                Button("Done", action: onDone)
                    .buttonStyle(.dsSecondary)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }

    // MARK: Copy

    private func title(saved: Int64) -> String {
        switch viewModel.outcome {
        case .replaced where saved > 0: return "−\(DS.Format.bytes(saved))"
        case .declined: return String(localized: "Photos not replaced")
        case .cancelled: return String(localized: "Cancelled")
        case .failed: return String(localized: "Didn't work")
        default: return viewModel.failedCount > 0 ? String(localized: "Didn't work") : String(localized: "Already optimal")
        }
    }

    private var summary: String {
        switch viewModel.outcome {
        case .declined:
            return viewModel.runRemovesLive
                ? String(localized: "Your library hasn't changed. The copies without Live are ready. Replace them whenever you like")
                : String(localized: "Your library hasn't changed. The compressed copies are ready. Replace them whenever you like")
        case .cancelled:
            return String(localized: "Nothing changed. All photos are still there")
        case .failed(let reason):
            return String(localized: "Your library hasn't changed. \(reason)")
        default:
            var parts: [String] = []
            let replaced = viewModel.replacedJobs.count
            if replaced > 0 { parts.append(String(localized: "\(replaced) photos replaced")) }
            if viewModel.skippedCount > 0 { parts.append(String(localized: "\(viewModel.skippedCount) already optimal")) }
            if viewModel.failedCount > 0 { parts.append(String(localized: "\(viewModel.failedCount) failed")) }
            if parts.isEmpty { return String(localized: "Your photos are already compressed efficiently. Nothing to do") }
            let text = parts.joined(separator: " · ")
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    private var note: String? {
        switch viewModel.outcome {
        case .replaced where !viewModel.replacedJobs.isEmpty:
            String(localized: "Photos are in the same place in your library. The originals are in Recently Deleted: empty that album to free up space right away, or restore them within 30 days.")
        case .declined:
            viewModel.runRemovesLive
                ? String(localized: "The originals are untouched. If you don't replace them, the copies without Live are simply deleted.")
                : String(localized: "The originals are untouched. If you don't replace them, the compressed copies are simply deleted.")
        default:
            nil
        }
    }
}

// MARK: - Row

/// One photo in the result list: thumbnail, details and before → after.
struct PhotoJobRow: View {
    let job: PhotoJob

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            VideoThumbnail(asset: job.photo.asset, pixelSide: 160)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(headline)
                    .dsFont(DS.Typography.callout)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(subtitle)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: DS.Spacing.xs)
            trailing
        }
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        let kind = job.photo.isLive ? "Live Photo" : (job.photo.isScreenshot ? String(localized: "Screenshot") : String(localized: "Photo"))
        let source = DS.Format.megapixels(job.photo.megapixels)
        guard let output = job.outputMegapixels, abs(output - job.photo.megapixels) > 0.2 else {
            return "\(kind) · \(source)"
        }
        return "\(kind) · \(source) → \(DS.Format.megapixels(output))"
    }

    private var subtitle: String {
        switch job.state {
        case .ready(let newBytes), .replaced(let newBytes):
            "\(DS.Format.bytes(job.photo.bytes)) → \(DS.Format.bytes(newBytes))"
        case .skipped: String(localized: "Already optimally compressed")
        case .failed(let reason): reason
        case .cancelled: String(localized: "Cancelled")
        // Live states, while the run's list is on screen.
        case .waiting: "\(DS.Format.bytes(job.photo.bytes)) · \(String(localized: "Queued"))"
        case .downloading(let p) where p > 0: String(localized: "Downloading from iCloud · \(Int(p * 100))%")
        case .downloading: String(localized: "Preparing photos…")
        case .compressing: String(localized: "Compressing…")
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch job.state {
        case .downloading, .compressing:
            CompressJobProgress(progress: job.progress)
        case .ready, .replaced:
            let share = Double(job.savedBytes) / Double(max(1, job.photo.bytes))
            Text(DS.Format.reduction(share))
                .dsFont(DS.Typography.caption)
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundStyle(DS.Swatch.keep.ink)
                .padding(.horizontal, DS.Spacing.xs)
                .padding(.vertical, DS.Spacing.xxs)
                .background(Capsule().fill(DS.Swatch.keep.soft))
        case .skipped:
            DSGlyphView(glyph: .feather, size: 20, color: DS.Palette.textTertiary)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(DS.Palette.Tint.delete)
        default:
            EmptyView()
        }
    }
}
