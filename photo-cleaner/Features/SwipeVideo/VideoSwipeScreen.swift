import SwiftUI

/// «Свайп видео»: the heaviest videos first, playing right on the card.
/// Left — delete, right — keep, up — «Лучшие моменты», down — compress. Each button shows how much it frees;
/// the toolbar keeps the running total, and the summary confirms everything at once.
struct VideoSwipeScreen: View {
    @State private var viewModel = VideoSwipeViewModel()
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { background }
            .navigationBarTitleDisplayMode(.inline)
            // Card swipes must never pop the screen; the back button still works.
            .disablesSwipeBack()
            .toolbar {
                if viewModel.libraryState == .ready, !viewModel.videos.isEmpty {
                    if viewModel.hasMoreCards {
                        ToolbarItem(placement: .principal) { progressHeader }
                    }
                    ToolbarItem(placement: .topBarTrailing) { freedButton }
                }
            }
            .dsToast($viewModel.toast)
            .swipeGuide(.videos, isEligible: viewModel.libraryState == .ready && viewModel.hasMoreCards)
            .onAppear { VideoCardPlayback.configureAudio(muted: viewModel.isMuted) }
            .onDisappear { VideoCardPlayback.configureAudio(muted: true) }
            .task { await viewModel.load() }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch viewModel.libraryState {
        case .loading:
            loadingView

        case .denied:
            DSEmptyState(
                systemName: "video.badge.exclamationmark",
                tint: DS.Palette.Tint.sunset,
                title: "Нужен доступ к видео",
                message: "Разрешите доступ к медиатеке в настройках, чтобы разобрать видео"
            ) {
                Button("Открыть настройки", action: viewModel.openSettings)
                    .buttonStyle(DSPrimaryButtonStyle(swatch: .sunset))
            }

        case .empty:
            DSEmptyState(
                systemName: "video.slash",
                tint: DS.Palette.Tint.sunset,
                title: "Видео нет",
                message: "Когда в медиатеке появятся видео, их можно будет разобрать здесь"
            )

        case .ready:
            if viewModel.hasMoreCards {
                deck
                    .transition(.opacity)
            } else {
                doneView
                    .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
        }
    }

    /// While the deck is up, its own full-screen mesh covers everything — skip the aurora
    /// behind it, whose 90pt blur the GPU would otherwise keep recompositing.
    @ViewBuilder
    private var background: some View {
        if viewModel.libraryState == .ready && viewModel.hasMoreCards {
            DS.Palette.background.ignoresSafeArea()
        } else {
            DSAuroraBackground()
        }
    }

    private var deck: some View {
        SwipeDeck(
            items: Array(viewModel.remainingVideos.prefix(4)),
            style: .videos,
            load: { video, size in
                let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
                return await viewModel.cardContent(for: video, targetSize: pixels)
            },
            onSwipe: { video, direction in viewModel.swipe(video, direction) },
            canUndo: viewModel.canUndo,
            onUndo: { viewModel.undo() },
            caption: { video, direction in viewModel.caption(for: video, direction) },
            accessory: { video, content in
                VideoCardActions(video: video, preview: content?.image, viewModel: viewModel)
            },
            media: { video, content, isTop in
                VideoCardMedia(video: video, content: content, isTop: isTop, isMuted: viewModel.isMuted)
            }
        )
    }

    private var loadingView: some View {
        VStack(spacing: DS.Spacing.l) {
            ModeIllustration(mode: .swipeVideos, size: 120, showsSparkles: true)
                .padding(DS.Spacing.l)
                .dsGlossy(.sunset, radius: 40)
                .phaseAnimator([false, true]) { view, phase in
                    view.scaleEffect(phase ? 1.03 : 0.97)
                } animation: { _ in .easeInOut(duration: 1.1) }

            VStack(spacing: DS.Spacing.xxs) {
                Text("Ищем тяжёлые видео")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Считаем, сколько места занимает каждое")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            ProgressView()
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, DS.Spacing.xxl)
    }

    // MARK: Toolbar

    private var progressHeader: some View {
        let total = viewModel.videos.count
        let position = min(viewModel.currentIndex + 1, total)
        let fraction = total > 0 ? CGFloat(viewModel.currentIndex) / CGFloat(total) : 0
        let barWidth: CGFloat = 96

        return VStack(spacing: 6) {
            Text("\(position) из \(total)")
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(DS.Palette.textPrimary)

            Capsule()
                .fill(DS.Palette.textTertiary.opacity(0.3))
                .frame(width: barWidth, height: 4)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(DS.Swatch.sunset.gradient)
                        .frame(width: max(4, barWidth * fraction), height: 4)
                }
        }
        .animation(.snappy, value: viewModel.currentIndex)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Видео \(position) из \(total)")
    }

    /// Running total of what the queued actions free; opens the summary.
    private var freedButton: some View {
        let hasQueue = viewModel.hasQueue
        let approximate = viewModel.compressSavings > 0

        return NavigationLink {
            VideoQueueReviewScreen(viewModel: viewModel)
        } label: {
            HStack(spacing: 6) {
                DSGlyphView(
                    glyph: .feather,
                    size: 17,
                    weight: 0.11,
                    style: hasQueue ? AnyShapeStyle(DS.Swatch.sunset.gradient) : AnyShapeStyle(DS.Palette.textTertiary)
                )
                if hasQueue {
                    Text((approximate ? "≈ " : "") + DS.Format.bytes(viewModel.freedBytes))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(viewModel.freedBytes)))
                        .foregroundStyle(DS.Palette.Tint.sunset)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .padding(.horizontal, 4)
            .animation(.snappy, value: viewModel.freedBytes)
        }
        .disabled(!hasQueue)
        .accessibilityLabel(hasQueue ? "Освободится \(DS.Format.bytes(viewModel.freedBytes)). Открыть итог" : "Пока ничего не выбрано")
    }

    // MARK: Done

    @ViewBuilder
    private var doneView: some View {
        if viewModel.hasQueue {
            ScrollView {
                VStack(spacing: DS.Spacing.l) {
                    DSSectionHeader(title: "Все видео просмотрены", subtitle: "Осталось подтвердить удаление и сжатие")
                        .padding(.top, DS.Spacing.xs)
                        .dsAppear(index: 0)
                    VideoSwipeSummary(viewModel: viewModel)
                    restoreKeptButton
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xl)
            }
            .scrollIndicators(.hidden)
        } else {
            VStack(spacing: DS.Spacing.xl) {
                Spacer()

                ModeIllustration(mode: .swipeVideos, size: 150, showsSparkles: true)
                    .padding(DS.Spacing.xl)
                    .dsGlossy(.sunset, radius: 44)
                    .dsAppear(index: 0)

                VStack(spacing: DS.Spacing.xs) {
                    Text("Всё чисто")
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("Вы просмотрели все видео")
                        .dsFont(DS.Typography.callout)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .dsAppear(index: 1)

                Spacer()

                Button("На главную") { dismiss() }
                    .buttonStyle(.dsSecondary)

                restoreKeptButton
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.l)
        }
    }
}

extension VideoSwipeScreen {
    @ViewBuilder
    fileprivate var restoreKeptButton: some View {
        if viewModel.keptCount > 0 {
            KeptRestoreButton(count: viewModel.keptCount, noun: "видео") {
                Task { await viewModel.restoreKept() }
            }
        }
    }
}

// MARK: - Review

/// The summary as its own page, reachable from the toolbar at any point of the deck.
struct VideoQueueReviewScreen: View {
    @Bindable var viewModel: VideoSwipeViewModel

    var body: some View {
        ScrollView {
            VideoSwipeSummary(viewModel: viewModel)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xl)
                .opacity(viewModel.hasQueue ? 1 : 0)
        }
        .scrollIndicators(.hidden)
        .overlay {
            if !viewModel.hasQueue {
                DSEmptyState(
                    systemName: "checkmark",
                    tint: DS.Palette.Tint.keep,
                    title: "Пока пусто",
                    message: "Свайпните видео влево, чтобы удалить, или вниз, чтобы сжать"
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(DS.Motion.standard, value: viewModel.hasQueue)
        .dsScreenBackground()
        .dsToast($viewModel.toast)
        .navigationTitle("Итог")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { VideoSwipeScreen() }
}
