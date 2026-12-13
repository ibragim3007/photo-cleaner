import Photos
import SwiftUI

/// Full-screen before / after for compressed videos: both play in sync, the divider
/// wipes between the original and the copy, double-tap zooms into details.
/// Several videos switch from the strip at the bottom.
struct VideoCompareScreen: View {
    let pairs: [VideoComparePair]

    @State private var selection: String
    @State private var controller = VideoCompareController()
    @State private var split: CGFloat = 0.5
    @State private var zoom: CGFloat = 1
    @State private var zoomAnchor: UnitPoint = .center
    @AppStorage("videoCompare.hintSeen") private var hintSeen = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(pairs: [VideoComparePair], startID: String) {
        self.pairs = pairs
        _selection = State(initialValue: pairs.contains { $0.id == startID } ? startID : pairs.first?.id ?? "")
    }

    private var current: VideoComparePair? { pairs.first { $0.id == selection } ?? pairs.first }
    private var index: Int { pairs.firstIndex { $0.id == selection } ?? 0 }

    var body: some View {
        ZStack {
            backdrop

            VStack(spacing: DS.Spacing.m) {
                topBar

                if let current {
                    VideoCompareCard(
                        pair: current,
                        controller: controller,
                        split: $split,
                        zoom: $zoom,
                        zoomAnchor: $zoomAnchor,
                        onInteract: { if !hintSeen { withAnimation(DS.Motion.standard) { hintSeen = true } } }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, DS.Spacing.screen)

                    hint

                    VStack(spacing: DS.Spacing.m) {
                        VideoCompareStats(pair: current)
                        VideoCompareTransport(controller: controller)
                    }
                    .padding(.horizontal, DS.Spacing.screen)

                    if pairs.count > 1 {
                        strip
                    }
                }
            }
            .padding(.bottom, DS.Spacing.xs)
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .task(id: selection) {
            guard let current else { return }
            await controller.load(current)
        }
        .onAppear { VideoCardPlayback.configureAudio(muted: true) }
        .onDisappear { controller.stop() }
        .onChange(of: scenePhase) { _, phase in
            phase == .active ? controller.resume() : controller.suspend()
        }
        .onChange(of: selection) {
            withAnimation(DS.Motion.standard) { zoom = 1 }
            DSHaptics.shared.play(.tap)
        }
    }

    // MARK: Backdrop

    /// Black with a soft glow taken from the current video.
    private var backdrop: some View {
        ZStack {
            Color.black
            if let current {
                VideoThumbnail(asset: current.original, pixelSide: 120)
                    .blur(radius: 70)
                    .opacity(0.45)
                    .scaleEffect(1.3)
                    .id(current.id)
                    .transition(.opacity)
            }
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.5), value: selection)
        .ignoresSafeArea()
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack {
            glassButton(label: "Закрыть") {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            } action: {
                dismiss()
            }

            Spacer()

            VStack(spacing: 2) {
                Text("До и после")
                    .dsFont(DS.Typography.headline)
                if pairs.count > 1 {
                    Text("\(index + 1) из \(pairs.count)")
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.6))
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(.white)
            .animation(DS.Motion.standard, value: index)

            Spacer()

            glassButton(label: controller.isMuted ? "Включить звук" : "Выключить звук") {
                DSGlyphView(glyph: controller.isMuted ? .soundOff : .soundOn, size: 20, color: .white)
                    .contentTransition(.opacity)
            } action: {
                controller.isMuted.toggle()
                DSHaptics.shared.play(.tap)
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.xs)
    }

    private func glassButton<Label: View>(
        label: String,
        @ViewBuilder content: () -> Label,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            content()
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.dsPressable)
        .accessibilityLabel(label)
    }

    // MARK: Hint

    @ViewBuilder
    private var hint: some View {
        if !hintSeen {
            HStack(spacing: DS.Spacing.xs) {
                DSGlyphView(glyph: .compare, size: 16, color: .white.opacity(0.7))
                Text("Двигайте шторку · двойное касание — приблизить")
            }
            .dsFont(DS.Typography.caption)
            .foregroundStyle(.white.opacity(0.7))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    // MARK: Strip

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: DS.Spacing.xs) {
                    ForEach(pairs) { pair in
                        let isSelected = pair.id == selection
                        Button {
                            withAnimation(DS.Motion.standard) { selection = pair.id }
                        } label: {
                            VideoThumbnail(asset: pair.original, pixelSide: 150)
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                                        .strokeBorder(isSelected ? AnyShapeStyle(DS.Swatch.grape.gradient) : AnyShapeStyle(.white.opacity(0.15)),
                                                      lineWidth: isSelected ? 3 : 1)
                                }
                                .scaleEffect(isSelected ? 1.08 : 0.94)
                                .opacity(isSelected ? 1 : 0.6)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.dsPressable)
                        .id(pair.id)
                        .accessibilityLabel("Видео \(DS.Format.duration(pair.duration)), \(DS.Format.reduction(pair.savedShare))")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection) { _, id in
                withAnimation(DS.Motion.standard) { proxy.scrollTo(id, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
        .frame(height: 60)
        .animation(DS.Motion.standard, value: selection)
    }
}

// MARK: - Card

/// The wipe itself: the poster until frames arrive, then both videos with the divider.
private struct VideoCompareCard: View {
    let pair: VideoComparePair
    let controller: VideoCompareController
    @Binding var split: CGFloat
    @Binding var zoom: CGFloat
    @Binding var zoomAnchor: UnitPoint
    var onInteract: () -> Void

    @State private var isDragging = false
    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        GeometryReader { geo in
            let size = fittedSize(in: geo.size)
            card(size: size)
                .frame(width: size.width, height: size.height)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private func fittedSize(in bounds: CGSize) -> CGSize {
        let ratio = max(pair.aspectRatio, 0.1)
        let width = min(bounds.width, bounds.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    private func card(size: CGSize) -> some View {
        ZStack {
            VideoThumbnail(asset: pair.original, pixelSide: max(size.width, size.height) * 2)
                .scaleEffect(zoom, anchor: zoomAnchor)

            VideoCompareSurface(
                before: controller.before,
                after: controller.after,
                split: split,
                zoom: zoom,
                zoomAnchor: zoomAnchor,
                onReadyChange: { controller.setLayersReady($0) }
            )
            .opacity(controller.isOnScreen ? 1 : 0)

            status

            divider
                .position(x: size.width * split, y: size.height / 2)
                .opacity(controller.phase == .failed ? 0 : 1)
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topLeading) {
            tag(title: "До", detail: DS.Format.resolution(shortSide: pair.originalShortSide), accent: false)
                .padding(DS.Spacing.s)
                .opacity(split > 0.22 ? 1 : 0)
        }
        .overlay(alignment: .topTrailing) {
            tag(title: "После", detail: DS.Format.resolution(shortSide: pair.compressedShortSide), accent: true)
                .padding(DS.Spacing.s)
                .opacity(split < 0.78 ? 1 : 0)
        }
        .overlay(alignment: .bottom) {
            if zoom > 1 {
                Button {
                    withAnimation(DS.Motion.standard) { zoom = 1 }
                } label: {
                    HStack(spacing: DS.Spacing.xxs) {
                        Image(systemName: "minus.magnifyingglass")
                        Text("\(String(format: "%.1f", zoom).replacingOccurrences(of: ".", with: ","))×")
                            .monospacedDigit()
                    }
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Spacing.s)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                }
                .buttonStyle(.dsPressable)
                .padding(DS.Spacing.s)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
                .accessibilityLabel("Уменьшить")
            }
        }
        .animation(.easeOut(duration: 0.15), value: split > 0.22)
        .animation(.easeOut(duration: 0.15), value: split < 0.78)
        .animation(DS.Motion.standard, value: zoom > 1)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
        .contentShape(shape)
        .gesture(drag(width: size.width))
        .simultaneousGesture(
            SpatialTapGesture(count: 2).onEnded { value in
                onInteract()
                withAnimation(DS.Motion.standard) {
                    if zoom > 1 {
                        zoom = 1
                    } else {
                        zoomAnchor = UnitPoint(x: value.location.x / size.width, y: value.location.y / size.height)
                        zoom = 2.5
                    }
                }
            }
        )
        .sensoryFeedback(.selection, trigger: zoom)
        .sensoryFeedback(.impact(weight: .light), trigger: isDragging) { _, new in new }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Сравнение до и после")
        .accessibilityValue("Оригинал \(DS.Format.bytes(pair.originalBytes)), сжатое \(DS.Format.bytes(pair.compressedBytes))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: split = min(0.96, split + 0.1)
            case .decrement: split = max(0.04, split - 0.1)
            @unknown default: break
            }
        }
    }

    // MARK: Status

    @ViewBuilder
    private var status: some View {
        switch controller.phase {
        case .loading(let download):
            ZStack {
                Color.black.opacity(0.35)
                if let download {
                    VStack(spacing: DS.Spacing.s) {
                        DSProgressRing(progress: download, swatch: .grape, lineWidth: 6) {
                            Text("\(Int((download * 100).rounded()))%")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .contentTransition(.numericText())
                        }
                        .frame(width: 64, height: 64)
                        Text("Загружаем оригинал из iCloud")
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                } else {
                    ProgressView().tint(.white).controlSize(.large)
                }
            }
            .transition(.opacity)
        case .failed:
            ZStack {
                Color.black.opacity(0.55)
                VStack(spacing: DS.Spacing.s) {
                    DSGlyphView(glyph: .compare, size: 34, color: .white.opacity(0.8))
                    Text("Не удалось открыть видео")
                        .dsFont(DS.Typography.headline)
                    Text("Возможно, его уже удалили из медиатеки")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(DS.Spacing.l)
            }
            .transition(.opacity)
        case .ready:
            if !controller.isOnScreen {
                Color.black.opacity(0.35).transition(.opacity)
            }
        }
    }

    // MARK: Divider

    private var divider: some View {
        ZStack {
            Rectangle()
                .fill(.white)
                .frame(width: 2.5)
                .shadow(color: .black.opacity(0.4), radius: 4)

            DSGlyphView(glyph: .compare, size: 22, weight: 0.1, color: .white)
                .frame(width: 46, height: 46)
                .background(Circle().fill(DS.Swatch.grape.gradient))
                .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                .shadow(color: DS.Swatch.grape.glow.opacity(0.55), radius: 12, y: 4)
                .scaleEffect(isDragging ? 1.14 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDragging)
        }
        .allowsHitTesting(false)
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    onInteract()
                }
                split = min(max(value.location.x / max(1, width), 0.04), 0.96)
            }
            .onEnded { _ in isDragging = false }
    }

    // MARK: Tags

    private func tag(title: String, detail: String, accent: Bool) -> some View {
        HStack(spacing: DS.Spacing.xxs) {
            Text(title)
            Text(detail)
                .fontWeight(.bold)
                .opacity(0.85)
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 6)
        .background {
            if accent {
                Capsule().fill(DS.Swatch.grape.gradient.opacity(0.85))
            } else {
                Capsule().fill(.black.opacity(0.3))
            }
        }
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
    }
}

// MARK: - Stats

/// "1,2 ГБ → 240 МБ" with the saving badge.
private struct VideoCompareStats: View {
    let pair: VideoComparePair

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Размер файла")
                    .dsFont(DS.Typography.overline)
                    .foregroundStyle(.white.opacity(0.55))
                HStack(spacing: DS.Spacing.xs) {
                    Text(DS.Format.bytes(pair.originalBytes))
                        .foregroundStyle(.white.opacity(0.6))
                        .strikethrough(color: .white.opacity(0.4))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.45))
                    Text(DS.Format.bytes(pair.compressedBytes))
                        .foregroundStyle(DS.Swatch.grape.gradient)
                        .brightness(0.15)
                }
                .dsFont(DS.Typography.cardTitle)
                .monospacedDigit()
                .contentTransition(.numericText())
            }
            Spacer(minLength: DS.Spacing.xs)
            Text(DS.Format.reduction(pair.savedShare))
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(.white)
                .padding(.horizontal, DS.Spacing.s)
                .padding(.vertical, 6)
                .background(Capsule().fill(DS.Swatch.keep.gradient))
                .shadow(color: DS.Swatch.keep.glow.opacity(0.4), radius: 8, y: 3)
        }
        .animation(DS.Motion.standard, value: pair.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Было \(DS.Format.bytes(pair.originalBytes)), стало \(DS.Format.bytes(pair.compressedBytes)), \(DS.Format.reduction(pair.savedShare))")
    }
}

// MARK: - Transport

/// Play / pause and a scrubbable line. The line runs on Core Animation between
/// position reports, so playback doesn't wake SwiftUI every frame.
private struct VideoCompareTransport: View {
    let controller: VideoCompareController

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            Button {
                controller.togglePause()
                DSHaptics.shared.play(.tap)
            } label: {
                Image(systemName: controller.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 17, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(DS.Swatch.grape.gradient))
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: DS.Swatch.grape.glow.opacity(0.45), radius: 10, y: 4)
            }
            .buttonStyle(.dsPressable)
            .disabled(controller.phase != .ready)
            .opacity(controller.phase == .ready ? 1 : 0.5)
            .accessibilityLabel(controller.isPaused ? "Воспроизвести" : "Пауза")

            scrubber

            Text("\(DS.Format.duration(controller.elapsed)) / \(DS.Format.duration(controller.duration))")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize()
        }
    }

    private var scrubber: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                PlaybackLineView(
                    progress: controller.progress,
                    isPlaying: controller.isPlaying,
                    duration: controller.duration
                )
                .frame(height: controller.isScrubbing ? 8 : 4)

                if controller.isScrubbing {
                    Circle()
                        .fill(.white)
                        .frame(width: 18, height: 18)
                        .shadow(color: .black.opacity(0.3), radius: 4)
                        .position(x: width * controller.progress, y: geo.size.height / 2)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        controller.beginScrub()
                        controller.scrub(to: value.location.x / max(1, width))
                    }
                    .onEnded { _ in controller.endScrub() }
            )
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: controller.isScrubbing)
        }
        .frame(height: 36)
        .disabled(controller.phase != .ready)
        .accessibilityElement()
        .accessibilityLabel("Позиция")
        .accessibilityValue(DS.Format.duration(controller.elapsed))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: controller.skip(by: 5)
            case .decrement: controller.skip(by: -5)
            @unknown default: break
            }
        }
    }
}
