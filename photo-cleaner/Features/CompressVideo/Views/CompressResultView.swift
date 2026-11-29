import SwiftUI

/// Summary after a run: how much was saved, per-video results,
/// and the choice to remove the originals.
struct CompressResultView: View {
    let viewModel: VideoCompressViewModel
    let onDone: () -> Void

    var body: some View {
        let saved = viewModel.savedBytes
        let doneCount = viewModel.doneJobs.count

        ScrollView {
            VStack(spacing: DS.Spacing.xl) {
                ModeIllustration(mode: .compressVideos, size: 132, showsSparkles: saved > 0)
                    .padding(DS.Spacing.l)
                    .dsGlossy(.grape, radius: 40)
                    .padding(.top, DS.Spacing.l)
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text(title(saved: saved))
                        .dsFont(DS.Typography.display)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(saved > 0 ? AnyShapeStyle(DS.Swatch.grape.gradient) : AnyShapeStyle(DS.Palette.textPrimary))
                        .contentTransition(.numericText())
                    Text(summary)
                        .dsFont(DS.Typography.callout)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .dsAppear(index: 1)

                if !viewModel.jobs.isEmpty {
                    VStack(spacing: DS.Spacing.s) {
                        ForEach(viewModel.jobs) { job in
                            CompressJobRow(job: job)
                        }
                    }
                    .padding(DS.Spacing.m)
                    .dsSurface()
                    .dsAppear(index: 2)
                }

                if doneCount > 0 {
                    HStack(alignment: .top, spacing: DS.Spacing.s) {
                        DSGlyphView(glyph: .shield, size: 20, style: DS.Swatch.keep.gradient)
                        Text(viewModel.originalsDeleted
                             ? "Оригиналы в «Недавно удалённых» — их можно вернуть в течение 30 дней."
                             : "Сжатые копии уже в медиатеке. Место освободится, когда вы удалите оригиналы.")
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.opacity)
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
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: DS.Spacing.s) {
                if doneCount > 0, !viewModel.originalsDeleted {
                    Button {
                        Task { await viewModel.deleteOriginals() }
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            if viewModel.isDeletingOriginals {
                                ProgressView().tint(.white)
                            }
                            Text("Удалить оригиналы · \(DS.Format.bytes(viewModel.doneJobs.reduce(0) { $0 + $1.video.bytes }))")
                        }
                    }
                    .buttonStyle(.dsDestructive)
                    .disabled(viewModel.isDeletingOriginals)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Button(doneCount > 0 && !viewModel.originalsDeleted ? "Оставить оригиналы" : "Готово", action: onDone)
                    .buttonStyle(.dsSecondary)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xs)
            .animation(DS.Motion.standard, value: viewModel.originalsDeleted)
        }
    }

    private func title(saved: Int64) -> String {
        if saved > 0 {
            return viewModel.originalsDeleted ? "Освобождено \(DS.Format.bytes(saved))" : "−\(DS.Format.bytes(saved))"
        }
        if viewModel.jobs.allSatisfy({ $0.state == .cancelled }) { return "Отменено" }
        return viewModel.failedCount > 0 ? "Не получилось" : "Уже оптимально"
    }

    private var summary: String {
        var parts: [String] = []
        let done = viewModel.doneJobs.count
        if done > 0 { parts.append("Сжато видео: \(done)") }
        if viewModel.skippedCount > 0 { parts.append("уже оптимальны: \(viewModel.skippedCount)") }
        if viewModel.failedCount > 0 { parts.append("с ошибкой: \(viewModel.failedCount)") }
        let cancelled = viewModel.jobs.filter { $0.state == .cancelled }.count
        if cancelled > 0 { parts.append("отменено: \(cancelled)") }
        if parts.isEmpty { return "Видео уже сжаты эффективно — делать ничего не пришлось" }
        if cancelled == viewModel.jobs.count { return "Ничего не изменилось — все видео на месте" }
        let text = parts.joined(separator: " · ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
