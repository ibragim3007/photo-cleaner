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
                ModeIllustration(mode: .compressPhotos, size: 132, showsSparkles: saved > 0)
                    .padding(DS.Spacing.l)
                    .dsGlossy(.sky, radius: 40)
                    .padding(.top, DS.Spacing.l)
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text(title(saved: saved))
                        .dsFont(DS.Typography.display)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(saved > 0 ? AnyShapeStyle(DS.Swatch.sky.gradient) : AnyShapeStyle(DS.Palette.textPrimary))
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
                        DSGlyphView(glyph: isReplaced ? .gridSpot : .shield, size: 20, style: DS.Swatch.keep.gradient)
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
        .safeAreaInset(edge: .bottom) { actions }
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
                        DSGlyphView(glyph: .gridSpot, size: 20, color: .white)
                        Text("Заменить \(viewModel.readyJobs.count) фото")
                    }
                }
                .buttonStyle(DSPrimaryButtonStyle(swatch: .sky))
                Button("Не заменять", action: onDone)
                    .buttonStyle(.dsSecondary)

            case .replaced:
                Button("Готово", action: onDone)
                    .buttonStyle(DSPrimaryButtonStyle(swatch: .sky))
                Button("Посмотреть в «Фото»", action: viewModel.openPhotosApp)
                    .buttonStyle(.dsSecondary)

            default:
                Button("Готово", action: onDone)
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
        case .declined: return "Фото не заменены"
        case .cancelled: return "Отменено"
        case .failed: return "Не получилось"
        default: return viewModel.failedCount > 0 ? "Не получилось" : "Уже оптимально"
        }
    }

    private var summary: String {
        switch viewModel.outcome {
        case .declined:
            let copies = viewModel.runRemovesLive ? "Копии без Live" : "Сжатые копии"
            return "Медиатека не изменилась. \(copies) готовы — замените, когда будете готовы"
        case .cancelled:
            return "Ничего не изменилось — все фото на месте"
        case .failed(let reason):
            return "Медиатека не изменилась. \(reason)"
        default:
            var parts: [String] = []
            let replaced = viewModel.replacedJobs.count
            if replaced > 0 { parts.append("Заменено фото: \(replaced)") }
            if viewModel.skippedCount > 0 { parts.append("уже оптимальны: \(viewModel.skippedCount)") }
            if viewModel.failedCount > 0 { parts.append("с ошибкой: \(viewModel.failedCount)") }
            if parts.isEmpty { return "Фото уже сжаты эффективно — делать ничего не пришлось" }
            let text = parts.joined(separator: " · ")
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    private var note: String? {
        switch viewModel.outcome {
        case .replaced where !viewModel.replacedJobs.isEmpty:
            "Фото на прежних местах в галерее. Оригиналы — в «Недавно удалённых»: очистите альбом, чтобы место освободилось сразу, или верните их в течение 30 дней."
        case .declined:
            viewModel.runRemovesLive
                ? "Оригиналы не тронуты. Если не заменять, копии без Live просто удалятся."
                : "Оригиналы не тронуты. Если не заменять, сжатые копии просто удалятся."
        default:
            nil
        }
    }
}

// MARK: - Row

/// One photo in the result list: thumbnail, details and before → after.
private struct PhotoJobRow: View {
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
        let kind = job.photo.isLive ? "Live Photo" : (job.photo.isScreenshot ? "Скриншот" : "Фото")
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
        case .skipped: "Уже сжато оптимально"
        case .failed(let reason): reason
        case .cancelled: "Отменено"
        default: DS.Format.bytes(job.photo.bytes)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch job.state {
        case .ready, .replaced:
            let share = Double(job.savedBytes) / Double(max(1, job.photo.bytes))
            Text(DS.Format.reduction(share))
                .dsFont(DS.Typography.caption)
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, DS.Spacing.xs)
                .padding(.vertical, DS.Spacing.xxs)
                .background(Capsule().fill(DS.Swatch.keep.gradient))
        case .skipped:
            DSGlyphView(glyph: .sparkle, size: 20, color: DS.Palette.textTertiary)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(DS.Palette.Tint.delete)
        default:
            EmptyView()
        }
    }
}
