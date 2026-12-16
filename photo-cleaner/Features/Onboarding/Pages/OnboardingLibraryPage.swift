import SwiftUI

/// Right after photo access: a short look through the library, then the big number — how much
/// could go, in gigabytes and in photos — and then what the library is made of (the same 3D pie
/// as in settings) with where the space hides.
struct OnboardingLibraryPage: View {
    /// Says whether the library has photos to try the swipes on, and hands over the
    /// estimate as paywall numbers, so the paywall later shows the same.
    let onContinue: (_ hasPhotos: Bool, _ paywall: PaywallInsights) -> Void

    @State private var stats = LibraryStats.shared
    @State private var breakdown: MediaBreakdown?
    @State private var estimate: LibraryCleanupEstimate?
    /// What the ring shows, 0…1: follows the real work, but never faster than a calm pace.
    @State private var shown: Double = 0
    @State private var phase: Phase = .loading

    private enum Phase { case loading, savings, report }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The look-through never feels rushed, even when the numbers are ready at once.
    private static let minimumDuration: Double = 4.6

    var body: some View {
        ZStack {
            switch (phase, breakdown, estimate) {
            case (.savings, let breakdown?, let estimate?):
                OnboardingSavingsReveal(
                    bytes: estimate.bytes,
                    photos: LibraryCleanupEstimate.photosWorth(estimate.bytes),
                    share: breakdown.shareText(estimate.bytes)
                ) {
                    withAnimation(.spring(response: 0.75, dampingFraction: 0.88)) { phase = .report }
                }
                .transition(.blurReplace)
            case (.report, let breakdown?, let estimate?):
                OnboardingLibraryReport(
                    breakdown: breakdown,
                    estimate: estimate,
                    countsUp: !Self.hasSavings(breakdown, estimate),
                    onContinue: { onContinue(breakdown.photoCount > 0, .onboarding(estimate)) }
                )
                .transition(.blurReplace)
            default:
                loading
                    .transition(.blurReplace)
            }
        }
        .task { await run() }
    }

    // MARK: Loading

    private var loading: some View {
        VStack(spacing: 0) {
            OnboardingTitle(
                title: "Изучаем медиатеку",
                subtitle: "Фото не\u{00A0}покидают ваш iPhone"
            )
            .onboardingHeading()
            .dsAppear(index: 1)

            DSProgressRing(progress: shown, swatch: .sky, lineWidth: 12, isActive: shown < 1) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int((shown * 100).rounded(.down)))")
                        .font(.system(size: 54, weight: .bold, design: .rounded))
                        .tracking(-1.5)
                    Text("%")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // The ring eases its own arc; the number just ticks.
                .transaction { $0.animation = nil }
            }
            .frame(width: 196, height: 196)
            .onboardingPop(delay: 0.1, from: 0.85)
            .frame(maxHeight: .infinity)

            VStack(spacing: 0) {
                ForEach(Stage.allCases, id: \.self) { stage in
                    stageRow(stage)
                    if stage != Stage.allCases.last {
                        Rectangle()
                            .fill(DS.Palette.hairline)
                            .frame(height: 1)
                            .padding(.leading, DS.Spacing.s + 22 + DS.Spacing.s)
                    }
                }
            }
            .padding(.vertical, DS.Spacing.xxs)
            .glassEffect(.regular, in: .rect(cornerRadius: DS.Radius.l))
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.xl)
            .dsAppear(index: 2)
        }
        .animation(DS.Motion.standard, value: Stage.done(at: shown))
        .onChange(of: Stage.done(at: shown)) { _, done in
            if done > 0 && done < Stage.allCases.count { DSHaptics.shared.play(.tap) }
        }
    }

    private func stageRow(_ stage: Stage) -> some View {
        let state = stage.state(at: shown)
        return HStack(spacing: DS.Spacing.s) {
            StageMark(state: state)
            Text(stage.title)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(state == .waiting ? DS.Palette.textTertiary : DS.Palette.textPrimary)
            Spacer(minLength: DS.Spacing.xs)
            if state == .done, let detail = detail(for: stage) {
                Text(detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .transition(.opacity.combined(with: .offset(x: 8)))
            }
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.s)
        .accessibilityElement(children: .combine)
    }

    private func detail(for stage: Stage) -> String? {
        switch stage {
        case .library:
            guard let breakdown else { return nil }
            return StorageBreakdownCard.filesText(breakdown.totalCount)
        case .videos:
            guard let estimate else { return nil }
            let count = estimate.heavyVideos.count + estimate.compressibleVideos.count
            return count == 0 ? "нет" : "\(Self.number(count)) \(DS.Format.plural(count, "ролик", "ролика", "роликов"))"
        case .live:
            guard let count = estimate?.livePhotos.count else { return nil }
            return count == 0 ? "нет" : "\(Self.number(count)) \(DS.Format.plural(count, "фото", "фото", "фото"))"
        case .series:
            guard let count = estimate?.series.count else { return nil }
            return count == 0 ? "нет" : "\(Self.number(count)) \(DS.Format.plural(count, "кадр", "кадра", "кадров"))"
        case .screenshots:
            guard let count = estimate?.screenshots.count else { return nil }
            return count == 0 ? "нет" : "\(Self.number(count)) \(DS.Format.plural(count, "снимок", "снимка", "снимков"))"
        }
    }

    private static func number(_ value: Int) -> String {
        value.formatted(.number.locale(DS.Format.locale))
    }

    // MARK: Work

    private func run() async {
        guard breakdown == nil else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoLibraryReport") {
            async let pacing: Void = advance()
            breakdown = OnboardingLibraryReport.demoBreakdown
            estimate = OnboardingLibraryReport.demoEstimate
            await pacing
            reveal()
            return
        }
        #endif
        stats.refresh()
        async let pacing: Void = advance()

        let measured = await waitForBreakdown()
        guard !Task.isCancelled else { return }
        breakdown = measured
        estimate = await Task.detached(priority: .userInitiated) { LibraryCleanupEstimate.measure() }.value

        await pacing
        guard !Task.isCancelled else { return }
        try? await Task.sleep(for: .milliseconds(500))
        reveal()
    }

    /// The big number first when there's something to free; straight to the report when not.
    private func reveal() {
        guard let breakdown, let estimate else { return }
        let next: Phase = Self.hasSavings(breakdown, estimate) ? .savings : .report
        if next == .report { DSHaptics.shared.play(.save) }
        withAnimation(.spring(response: 0.75, dampingFraction: 0.88)) { phase = next }
    }

    private static func hasSavings(_ breakdown: MediaBreakdown, _ estimate: LibraryCleanupEstimate) -> Bool {
        breakdown.totalCount > 0 && estimate.bytes >= LibraryCleanupEstimate.worthMentioning
    }

    private func waitForBreakdown() async -> MediaBreakdown {
        while !Task.isCancelled {
            if let breakdown = stats.breakdown { return breakdown }
            if stats.state == .noAccess { return MediaBreakdown() }
            try? await Task.sleep(for: .milliseconds(80))
        }
        return MediaBreakdown()
    }

    /// Moves the ring toward the real progress, no faster than an uneven pace
    /// (`LoadingPace`) that takes `minimumDuration` in all.
    private func advance() async {
        let start = Date.now
        let schedule = LoadingPace.random(duration: Self.minimumDuration)
        while !Task.isCancelled {
            let elapsed = Date.now.timeIntervalSince(start)
            let pace = reduceMotion ? 1 : schedule.progress(at: elapsed)
            let next = min(target, pace)
            if next > shown { shown = next }
            if shown >= 1 { return }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// How far the real work is. The first stage covers the library scan; the rest wait for the estimate.
    private var target: Double {
        if estimate != nil { return 1 }
        if breakdown != nil { return Stage.library.end }
        if case .scanning(let progress) = stats.state { return Stage.library.end * 0.97 * progress }
        return 0
    }

    // MARK: Stages

    fileprivate enum Stage: Int, CaseIterable {
        case library, videos, series, live, screenshots

        var title: String {
            switch self {
            case .library: "Считаем фото и видео"
            case .videos: "Проверяем видео"
            case .series: "Находим серии и дубли"
            case .live: "Проверяем Live-фото"
            case .screenshots: "Проверяем скриншоты"
            }
        }

        /// Where the stage ends on the ring.
        var end: Double {
            switch self {
            case .library: 0.3
            case .videos: 0.5
            case .series: 0.7
            case .live: 0.86
            case .screenshots: 1
            }
        }

        var start: Double { self == .library ? 0 : Stage(rawValue: rawValue - 1)!.end }

        func state(at progress: Double) -> StageMark.State {
            if progress >= end { return .done }
            if progress >= start { return .active }
            return .waiting
        }

        static func done(at progress: Double) -> Int {
            allCases.filter { progress >= $0.end }.count
        }
    }
}

// MARK: - Pace

/// How fast the look-through may go: not a smooth curve but the way real work looks —
/// quick runs, moments where it hangs on something, a last hold just short of the end.
/// Made fresh each time, so no two runs move alike.
private struct LoadingPace {
    /// (seconds, progress) the pace passes through, from (0, 0) to (duration, 1).
    private let points: [(time: Double, progress: Double)]

    static func random(duration: Double) -> LoadingPace {
        // Steps in relative time first; scaled to `duration` at the end.
        var steps: [(time: Double, progress: Double)] = [(0, 0)]
        var progress = 0.0
        var time = 0.0

        func step(to next: Double, taking span: Double) {
            progress = min(1, next)
            time += span
            steps.append((time, progress))
        }

        // A short warm-up: the first percent comes slowly.
        step(to: .random(in: 0.02...0.05), taking: .random(in: 0.35...0.5))
        while progress < 0.88 {
            // A run: a good piece in little time.
            let run = Double.random(in: 0.07...0.17)
            step(to: min(0.88, progress + run), taking: run * .random(in: 2.2...3.4))
            // Now and then it hangs on something, creeping a percent at most.
            if progress < 0.86, Double.random(in: 0...1) < 0.45 {
                step(to: progress + .random(in: 0...0.01), taking: .random(in: 0.25...0.55))
            }
        }
        // The last hold short of the end, then the finish.
        step(to: .random(in: 0.93...0.97), taking: .random(in: 0.2...0.3))
        step(to: progress + 0.005, taking: .random(in: 0.35...0.55))
        step(to: 1, taking: .random(in: 0.15...0.22))

        let scale = duration / time
        return LoadingPace(points: steps.map { ($0.time * scale, $0.progress) })
    }

    /// Progress at `elapsed` seconds: eased between the points, so each run speeds up and settles.
    func progress(at elapsed: Double) -> Double {
        guard let last = points.last, elapsed < last.time else { return 1 }
        guard let index = points.firstIndex(where: { $0.time > elapsed }), index > 0 else { return 0 }
        let from = points[index - 1], to = points[index]
        let t = (elapsed - from.time) / (to.time - from.time)
        let eased = t * t * (3 - 2 * t)
        return from.progress + (to.progress - from.progress) * eased
    }
}

// MARK: - Stage mark

/// A step's state on the left of its row: an empty ring, a spinning arc, then a check.
private struct StageMark: View {
    enum State { case waiting, active, done }

    let state: State

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spins = false

    private static let size: CGFloat = 22

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(DS.Palette.textTertiary.opacity(state == .waiting ? 0.45 : 0.22), lineWidth: 1.5)

            if state == .active {
                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(DS.Swatch.sky.colors[1], style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .padding(0.75)
                    .rotationEffect(.degrees(spins ? 360 : 0))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spins = true }
                    }
                    .transition(.opacity)
            }

            if state == .done {
                ZStack {
                    Circle().fill(DS.Swatch.sky.gradient)
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                }
                .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(width: Self.size, height: Self.size)
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: state)
        .accessibilityHidden(true)
    }
}

// MARK: - Report

private extension MediaBreakdown {
    /// Everything the photo swipes deal: all but the videos.
    var photoCount: Int { totalCount - bucket(.videos).count }
}

/// The result: the library at a glance, then what can go.
private struct OnboardingLibraryReport: View {
    let breakdown: MediaBreakdown
    let estimate: LibraryCleanupEstimate
    /// The headline number counts up — off when the reveal before has just done it.
    var countsUp = true
    let onContinue: () -> Void

    @State private var selection: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if breakdown.totalCount == 0 {
                    emptyLibrary
                } else {
                    VStack(spacing: DS.Spacing.l) {
                        OnboardingTitle(
                            title: "Ваша медиатека",
                            subtitle: "\(DS.Format.bytes(breakdown.totalBytes)) · \(StorageBreakdownCard.filesText(breakdown.totalCount))"
                        )
                        .padding(.horizontal, DS.Spacing.xxs)
                        .dsAppear(index: 0)

                        if breakdown.totalBytes > 0 {
                            VStack(spacing: DS.Spacing.s) {
                                DSPie3D(slices: slices, selection: $selection)
                                    .frame(height: 176)
                                legend
                                    .padding(.top, -DS.Spacing.m)
                                    .dsAppear(index: 2)
                            }
                        }

                        OnboardingCleanupCard(breakdown: breakdown, estimate: estimate, countsUp: countsUp)
                            .dsAppear(index: 3)
                    }
                        .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, DS.Spacing.l)
                    .padding(.bottom, DS.Spacing.m)
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            OnboardingFooter(title: continueTitle, swatch: .sky, action: onContinue)
                .dsAppear(index: 4)
        }
    }

    /// The next step is the swipe try-out on the user's own photos — unless there are none.
    private var continueTitle: String {
        breakdown.photoCount > 0 ? "Попробовать \(OnboardingTour.cardCount) свайпов" : "Продолжить"
    }

    // MARK: Pie

    private var slices: [DSPie3D.Slice] {
        breakdown.kinds.map { kind in
            let bytes = breakdown.bucket(kind).bytes
            return DSPie3D.Slice(id: "\(kind)", value: Double(bytes), colors: kind.swatch.colors, label: breakdown.shareText(bytes))
        }
    }

    /// Centered chips, two to a row.
    private var legend: some View {
        let kinds = breakdown.kinds
        let rows = stride(from: 0, to: kinds.count, by: 2).map { Array(kinds[$0..<min($0 + 2, kinds.count)]) }
        return VStack(spacing: 0) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: DS.Spacing.xxs) {
                    ForEach(row, id: \.self) { kind in
                        legendItem(kind)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func legendItem(_ kind: MediaBreakdown.Kind) -> some View {
        let id = "\(kind)"
        let isSelected = selection == id
        return Button {
            DSHaptics.shared.play(.tap)
            withAnimation(DS.Motion.standard) { selection = isSelected ? nil : id }
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                Circle()
                    .fill(kind.swatch.gradient)
                    .frame(width: 9, height: 9)
                    .scaleEffect(isSelected ? 1.3 : 1)
                Text(kind.title)
                    .foregroundStyle(DS.Palette.textSecondary)
                Text(DS.Format.bytes(breakdown.bucket(kind).bytes))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
            }
            .dsFont(DS.Typography.callout)
            .lineLimit(1)
            .padding(.horizontal, DS.Spacing.s)
            .padding(.vertical, DS.Spacing.xs)
            .background(Capsule().fill(DS.Palette.surfaceMuted.opacity(isSelected ? 1 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(kind.title): \(DS.Format.bytes(breakdown.bucket(kind).bytes)), \(kind.countText(breakdown.bucket(kind).count))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    #if DEBUG
    /// `-demoLibraryReport`: a full library for the Simulator's near-empty one.
    static let demoBreakdown: MediaBreakdown = {
        var breakdown = MediaBreakdown()
        breakdown.buckets = [
            .videos: .init(count: 1_240, bytes: 21_400_000_000),
            .photos: .init(count: 9_870, bytes: 18_200_000_000),
            .live: .init(count: 1_630, bytes: 6_100_000_000),
            .screenshots: .init(count: 740, bytes: 1_900_000_000),
        ]
        return breakdown
    }()

    static let demoEstimate = LibraryCleanupEstimate(
        heavyVideos: .init(count: 14, bytes: 6_400_000_000),
        compressibleVideos: .init(count: 96, bytes: 2_300_000_000),
        series: .init(count: 320, bytes: 1_100_000_000),
        livePhotos: .init(count: 1_480, bytes: 2_700_000_000),
        screenshots: .init(count: 740, bytes: 1_900_000_000)
    )
    #endif

    // MARK: Empty

    private var emptyLibrary: some View {
        VStack(spacing: DS.Spacing.l) {
            DSGlossyBadge(systemName: "photo.on.rectangle.angled", swatch: .sky, size: DS.Size.iconBadgeLarge)
                .onboardingPop(delay: 0.1)
            OnboardingTitle(
                title: "Медиатека пока пустая",
                subtitle: "Когда появятся фото и\u{00A0}видео, подскажем, что можно убрать"
            )
        }
        .padding(.horizontal, DS.Spacing.screen + DS.Spacing.xxs)
        .padding(.top, 120)
    }
}

// MARK: - Cleanup card

/// The headline: how much space could come back, what it means in photos, and where it hides.
private struct OnboardingCleanupCard: View {
    let breakdown: MediaBreakdown
    let estimate: LibraryCleanupEstimate
    var countsUp = true

    @State private var counted: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasFindings: Bool { estimate.bytes >= LibraryCleanupEstimate.worthMentioning }

    var body: some View {
        Group {
            if hasFindings { findings } else { allClear }
        }
        .padding(DS.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsSurface()
    }

    // MARK: Findings

    private var findings: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Можно освободить")
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Palette.textSecondary)
                    Spacer()
                    Text("\(breakdown.shareText(estimate.bytes)) медиатеки")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Swatch.keep.colors[1])
                        .padding(.horizontal, DS.Spacing.xs)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(DS.Swatch.keep.colors[1].opacity(0.12)))
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("≈")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Palette.textTertiary)
                    CountingBytes(value: counted)
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .tracking(-1.2)
                        .foregroundStyle(DS.Swatch.keep.gradient)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Можно освободить примерно \(DS.Format.bytes(estimate.bytes))")

                photosLine
            }

            Rectangle()
                .fill(DS.Palette.hairline)
                .frame(height: 1)

            VStack(spacing: DS.Spacing.s) {
                ForEach(rows) { row in
                    rowView(row)
                }
            }
        }
        .onAppear {
            guard counted == 0 else { return }
            let target = Double(estimate.bytes)
            if reduceMotion || !countsUp {
                counted = target
            } else {
                withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.4).delay(0.55)) { counted = target }
            }
        }
    }

    private var photosLine: some View {
        let photos = LibraryCleanupEstimate.photosWorth(estimate.bytes)
        let number = photos.formatted(.number.locale(DS.Format.locale))
        return Text("Хватит ещё на\u{00A0}\(Text("\(number)\u{00A0}\(DS.Format.plural(photos, "новое фото", "новых фото", "новых фото"))").foregroundStyle(DS.Palette.textPrimary).fontWeight(.semibold))")
            .dsFont(DS.Typography.callout)
            .foregroundStyle(DS.Palette.textSecondary)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Rows

    private struct Row: Identifiable {
        let id: String
        let symbol: String
        let swatch: DS.Swatch
        let title: String
        let detail: String
        let bytes: Int64
    }

    private var rows: [Row] {
        let all = [
            Row(
                id: "videos", symbol: "play.fill", swatch: .sunset, title: "Тяжёлые видео",
                detail: "\(Self.count(estimate.heavyVideos.count, "ролик", "ролика", "роликов")) от\u{00A0}100\u{00A0}МБ",
                bytes: estimate.heavyVideos.bytes
            ),
            Row(
                id: "compress", symbol: "arrow.down.right.and.arrow.up.left", swatch: .lagoon, title: "Сжатие видео",
                detail: "\(Self.count(estimate.compressibleVideos.count, "ролик", "ролика", "роликов")) станут вдвое легче",
                bytes: estimate.compressibleVideos.bytes
            ),
            Row(
                id: "live", symbol: "livephoto", swatch: .sky, title: "Live-фото",
                detail: "\(Self.count(estimate.livePhotos.count, "фото", "фото", "фото")) без\u{00A0}движения",
                bytes: estimate.livePhotos.bytes
            ),
            Row(
                id: "series", symbol: "square.on.square.fill", swatch: .grape, title: "Серии и дубли",
                detail: "\(Self.count(estimate.series.count, "лишний кадр", "лишних кадра", "лишних кадров"))",
                bytes: estimate.series.bytes
            ),
            Row(
                id: "screenshots", symbol: "camera.viewfinder", swatch: .amber, title: "Скриншоты",
                detail: Self.count(estimate.screenshots.count, "снимок экрана", "снимка экрана", "снимков экрана"),
                bytes: estimate.screenshots.bytes
            ),
        ]
        return all.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
    }

    private func rowView(_ row: Row) -> some View {
        HStack(spacing: DS.Spacing.s) {
            DSGlossyBadge(systemName: row.symbol, swatch: row.swatch, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .dsFont(DS.Typography.callout)
                    .fontWeight(.medium)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(row.detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .monospacedDigit()
            }
            .lineLimit(1)
            Spacer(minLength: DS.Spacing.xs)
            Text(DS.Format.bytes(row.bytes))
                .dsFont(DS.Typography.callout)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private static func count(_ value: Int, _ one: String, _ few: String, _ many: String) -> String {
        "\(value.formatted(.number.locale(DS.Format.locale))) \(DS.Format.plural(value, one, few, many))"
    }

    // MARK: All clear

    private var allClear: some View {
        HStack(spacing: DS.Spacing.s) {
            DSGlossyBadge(systemName: "checkmark", swatch: .keep, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Лишнего почти нет")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Медиатека в\u{00A0}порядке — подскажем, когда появится что убрать")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Bytes that count up when `value` is animated.
private struct CountingBytes: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(DS.Format.bytes(Int64(value)))
    }
}

#Preview("Library") {
    OnboardingLibraryPage { _, _ in }
        .background(OnboardingBackground())
}
