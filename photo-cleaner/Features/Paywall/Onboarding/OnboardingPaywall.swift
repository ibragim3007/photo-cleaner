import SwiftUI

enum OnboardingPaywallPage: String {
    case found, result, plans

    /// In Debug, `-paywallPage plans` (any case name) opens the paywall right there.
    static var launchPage: OnboardingPaywallPage? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-paywallPage"), arguments.indices.contains(index + 1) {
            return OnboardingPaywallPage(rawValue: arguments[index + 1])
        }
        #endif
        return nil
    }
}

/// The paywall that ends onboarding, told with the user's own photos. One thought per page:
///
/// 1. **Found** — their heaviest videos, a real series, their screenshots, already picked out
///    and marked. «Продолжить» sweeps them away.
/// 2. **Result** — how much free space that leaves, against now.
/// 3. **Plans** — the same photos once more, what Premium does with this very library, one plan;
///    the others wait in a sheet (`PaywallPlansSheet`).
///
/// A tidy library has nothing to show on the first two and opens on the plans.
/// Buying, closing and the plans themselves stay with `PaywallView`: it hands over the footer.
struct OnboardingPaywall<PlansFooter: View>: View {
    /// `nil` while the library is being measured.
    let numbers: PaywallInsights?
    /// A page came up; the plans are on screen with `.plans`.
    let onPage: (OnboardingPaywallPage) -> Void
    /// The plan and the buy button.
    @ViewBuilder let footer: () -> PlansFooter

    @State private var page: OnboardingPaywallPage?
    @State private var photos = PaywallPhotos()

    var body: some View {
        ZStack {
            if let numbers, let page {
                switch page {
                case .found:
                    PaywallFoundPage(numbers: numbers, photos: photos) { show(.result) }
                        .transition(.onboardingPage)
                case .result:
                    PaywallResultPage(numbers: numbers) { show(.plans) }
                        .transition(.onboardingPage)
                case .plans:
                    PaywallPlansPage(numbers: numbers, photos: photos, footer: footer)
                        .transition(.onboardingPage)
                }
            } else {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityLabel("Looking through your library")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: numbers, initial: true) { _, numbers in
            guard let numbers else { return }
            photos.load(numbers.samples)
            guard page == nil else { return }
            show(OnboardingPaywallPage.launchPage ?? (numbers.hasFindings ? .found : .plans))
        }
    }

    private func show(_ next: OnboardingPaywallPage) {
        withAnimation(.easeInOut(duration: 0.3)) { page = next }
        onPage(next)
    }
}

// MARK: - Found

/// «Можно вернуть 14 ГБ» over the photos and videos it's made of, each kind on its own card.
private struct PaywallFoundPage: View {
    let numbers: PaywallInsights
    let photos: PaywallPhotos
    let onContinue: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isMarked = false
    @State private var isLeaving = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: DS.Spacing.xs) {
                let amount = Text(DS.Format.bytes(numbers.reclaimable)).foregroundStyle(DS.Palette.accentInk)
                Text("You can get back \(amount)")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Found in your library. What goes is up to\u{00A0}you")
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .onboardingHeading()
            .dsAppear(index: 0)

            GeometryReader { geo in
                ScrollView {
                    cards
                        .padding(.horizontal, DS.Spacing.screen)
                        .padding(.vertical, DS.Spacing.l)
                        .frame(height: min(560, max(400, geo.size.height)))
                        .frame(minHeight: geo.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .scrollClipDisabled()
            }
            .zIndex(-1)

            OnboardingFooter(title: String(localized: "Continue"), action: sweep)
                .dsAppear(index: 5)
        }
        .task { await markAll() }
    }

    // MARK: Cards

    private struct Card: Identifiable {
        let category: PaywallInsights.Category
        let samples: [LibraryCleanupEstimate.Sample]
        var id: PaywallInsights.Category.Kind { category.kind }
    }

    /// The kinds that have pictures to show, the most telling first; three at most.
    private var shown: [Card] {
        let kinds: [PaywallInsights.Category.Kind] = [.videos, .similar, .screenshots, .live, .compress]
        let cards: [Card] = kinds.compactMap { kind in
            guard let category = numbers.categories.first(where: { $0.kind == kind }) else { return nil }
            let samples = photos.available(samples(for: kind))
            // One frame isn't a series.
            guard samples.count >= (kind == .similar ? 2 : 1) else { return nil }
            return Card(category: category, samples: samples)
        }
        return Array(cards.prefix(3))
    }

    private func samples(for kind: PaywallInsights.Category.Kind) -> [LibraryCleanupEstimate.Sample] {
        let samples = numbers.samples
        return switch kind {
        case .videos: samples.videos.filter { $0.bytes >= LibraryDigest.heavyVideoThreshold }
        case .compress: samples.videos.filter { $0.bytes < LibraryDigest.heavyVideoThreshold }
        case .similar: samples.series
        case .screenshots: samples.screenshots
        case .live: samples.livePhotos
        case .junk: []
        }
    }

    private var cards: some View {
        let shown = shown
        let rest = numbers.categories.filter { category in !shown.contains { $0.id == category.kind } }
        return VStack(spacing: DS.Spacing.grid) {
            if let lead = shown.first {
                card(lead, isWide: true)
                    .dsAppear(index: 1)
            }
            if shown.count > 1 {
                HStack(spacing: DS.Spacing.grid) {
                    ForEach(shown.dropFirst()) { item in
                        card(item, isWide: shown.count == 2)
                    }
                }
                .dsAppear(index: 2)
            }
            if !rest.isEmpty {
                restLine(rest)
                    .dsAppear(index: 3)
            }
        }
    }

    private func card(_ card: Card, isWide: Bool) -> some View {
        let isFilm = card.id == .videos || card.id == .compress
        return VStack(alignment: .leading, spacing: DS.Spacing.s) {
            GeometryReader { geo in
                Group {
                    if isFilm {
                        film(card, isWide: isWide, size: geo.size)
                    } else {
                        fan(card, size: geo.size)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }

            HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                // Side by side the two lines stack; a wide card says it in one.
                let layout = isWide
                    ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: DS.Spacing.xs))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
                layout {
                    Text(card.category.detail)
                        .dsFont(isWide ? DS.Typography.headline : DS.Typography.caption)
                        .foregroundStyle(isWide ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if isWide { Spacer(minLength: 0) }
                    Text(DS.Format.bytes(card.category.bytes))
                        .dsFont(DS.Typography.cardTitle)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, DS.Spacing.xxs)
        }
        .padding(DS.Spacing.s)
        .dsSurface()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(card.category.title): \(card.category.detail), \(DS.Format.bytes(card.category.bytes))")
    }

    /// The heaviest video big, the next ones beside it.
    private func film(_ card: Card, isWide: Bool, size: CGSize) -> some View {
        let samples = Array(card.samples.prefix(isWide ? 3 : 1))
        let mark: PaywallPhotoTile.Mark = card.id == .compress ? .compress : .delete
        return HStack(spacing: DS.Spacing.xs) {
            if let first = samples.first {
                videoTile(first, index: 0, mark: mark)
            }
            if samples.count > 1 {
                VStack(spacing: DS.Spacing.xs) {
                    ForEach(Array(samples.dropFirst().enumerated()), id: \.element) { index, sample in
                        videoTile(sample, index: index + 1, mark: mark)
                    }
                }
                .frame(width: size.width * 0.36)
            }
        }
    }

    private func videoTile(_ sample: LibraryCleanupEstimate.Sample, index: Int, mark: PaywallPhotoTile.Mark) -> some View {
        PaywallPhotoTile(
            image: photos.images[sample.picture], mark: mark, isMarked: isMarked,
            caption: sample.bytes > 0 ? DS.Format.bytes(sample.bytes) : nil, isVideo: true
        )
        .modifier(PaywallSweep(isGone: isLeaving, index: index))
        .animation(markAnimation(index), value: isMarked)
    }

    private func fan(_ card: Card, size: CGSize) -> some View {
        let aspect: CGFloat = card.id == .screenshots ? 1.6 : 4 / 3
        // As tall as the card allows, with room for the tilt and the marks.
        let width = min((size.height - 20) / aspect, size.width * 0.52)
        let marks: (Int) -> PaywallPhotoTile.Mark = { index in
            switch card.id {
            // The best frame of the series stays.
            case .similar: index == 0 ? .keep : .delete
            case .live: .still
            default: .delete
            }
        }
        return PaywallPhotoFan(
            cards: card.samples.prefix(3).enumerated().map { index, sample in
                .init(id: index, image: photos.images[sample.picture], mark: marks(index))
            },
            width: max(20, width), aspect: aspect, spread: 0.46,
            isMarked: isMarked, markSize: 24, isLeaving: isLeaving
        )
        .animation(markAnimation(card.id == .similar ? 3 : 5), value: isMarked)
    }

    /// «Ещё 5 ГБ: Live Photos, Сжатие видео» — so the cards add up to the number on top.
    private func restLine(_ rest: [PaywallInsights.Category]) -> some View {
        let bytes = DS.Format.bytes(rest.reduce(0) { $0 + $1.bytes })
        return HStack(spacing: DS.Spacing.s) {
            HStack(spacing: -6) {
                ForEach(rest.prefix(3)) { category in
                    Image(systemName: category.symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(category.swatch.onFill)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(category.swatch.fill))
                        .padding(2)
                        .background(Circle().fill(DS.Palette.surface))
                }
            }
            Text(rest.map(\.title).formatted(.list(type: .and, width: .narrow).locale(DS.Format.locale)))
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Text(verbatim: "+\u{00A0}\(bytes)")
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize()
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.s)
        .dsSurface()
        .accessibilityElement(children: .combine)
    }

    // MARK: Motion

    private func markAnimation(_ index: Int) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.55).delay(Double(index) * 0.13)
    }

    /// The marks land one by one once the photos are in place.
    private func markAll() async {
        guard !isMarked else { return }
        try? await Task.sleep(for: .seconds(reduceMotion ? 0 : 0.8))
        guard !Task.isCancelled else { return }
        isMarked = true
        guard !reduceMotion else { return }
        DSHaptics.shared.play(script: (0..<6).map { .tap(at: Double($0) * 0.13, intensity: 0.45, sharpness: 0.8) })
    }

    private func sweep() {
        guard !isLeaving else { return }
        isLeaving = true
        DSHaptics.shared.play(.delete)
        Task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.1 : 0.45))
            onContinue()
        }
    }
}

// MARK: - Result

/// What the cleanup leaves: free space against now — or, when there's plenty of it already,
/// a library that much lighter.
private struct PaywallResultPage: View {
    let numbers: PaywallInsights
    let onContinue: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownBytes: Double = 0
    @State private var isGrown = false

    /// The gain has to be seen next to the free space it adds to.
    private static let visibleShare = 0.2

    private var gain: Int64 { numbers.reclaimable }

    /// Free space when the gain shows there, the library otherwise.
    private var showsFreeSpace: Bool {
        guard let storage = numbers.storage else { return false }
        return Double(gain) >= Double(storage.free) * Self.visibleShare || numbers.libraryBytes <= gain
    }

    private var before: Int64 { showsFreeSpace ? numbers.storage?.free ?? 0 : numbers.libraryBytes }
    private var after: Int64 { showsFreeSpace ? before + gain : max(0, before - gain) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: DS.Spacing.xl) {
                        heading
                            .dsAppear(index: 0)
                        PaywallBeforeAfter(before: before, after: after, isGrown: isGrown)
                            .frame(height: min(320, max(200, geo.size.height - 320)))
                            .dsAppear(index: 1)
                        equivalents
                            .dsAppear(index: 3)
                    }
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.vertical, DS.Spacing.l)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }

            OnboardingFooter(title: String(localized: "Continue")) {
                DSHaptics.shared.play(.tap)
                onContinue()
            }
            .dsAppear(index: 4)
        }
        .onAppear {
            shownBytes = Double(before)
            guard !reduceMotion else {
                shownBytes = Double(after)
                isGrown = true
                return
            }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.4).delay(0.5)) { shownBytes = Double(after) }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.72).delay(0.5)) { isGrown = true }
            DSHaptics.shared.play(script: [
                .buzz(at: 0.5, duration: 0.6, intensity: 0.35, sharpness: 0.3),
                .tap(at: 1.15, intensity: 0.9, sharpness: 0.45),
            ])
        }
    }

    private var heading: some View {
        VStack(spacing: DS.Spacing.xxs) {
            Text(showsFreeSpace ? "Your iPhone will have" : "Your library will take up")
                .dsFont(DS.Typography.title)
                .foregroundStyle(DS.Palette.textPrimary)
            CountingBytesText(bytes: shownBytes)
                .font(.system(size: 76, weight: .heavy, design: .rounded))
                .tracking(-2.5)
                .foregroundStyle(DS.Palette.accentInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(showsFreeSpace ? "free, instead of \(DS.Format.bytes(before)) now" : "instead of \(DS.Format.bytes(before)) now")
                .dsFont(DS.Typography.body)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            showsFreeSpace
                ? "Your iPhone will have \(DS.Format.bytes(after)) free, instead of \(DS.Format.bytes(before)) now"
                : "Your library will take up \(DS.Format.bytes(after)), instead of \(DS.Format.bytes(before)) now"
        )
        .accessibilityAddTraits(.isHeader)
    }

    /// The same space in photos and in hours of video.
    private var equivalents: some View {
        VStack(spacing: DS.Spacing.s) {
            Text("That's enough room for")
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
            HStack(spacing: DS.Spacing.grid) {
                equivalent(
                    symbol: "photo.fill", swatch: .ocean,
                    value: numbers.photosWorth.formatted(.number.locale(DS.Format.locale)),
                    label: DS.Format.unitWord(String(localized: "onboarding.newPhotosWord", defaultValue: "\(numbers.photosWorth) new photos", comment: "Shown after a big number; the number itself is dropped on screen"))
                )
                equivalent(
                    symbol: "video.fill", swatch: .sunset,
                    value: PaywallInsights.videoTime(gain),
                    label: String(localized: "of Full HD video")
                )
            }
        }
    }

    private func equivalent(symbol: String, swatch: DS.Swatch, value: String, label: String) -> some View {
        HStack(spacing: DS.Spacing.s) {
            OnboardingIconBadge(icon: .symbol(symbol), swatch: swatch, size: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "≈\u{00A0}\(value)")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(label)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.s)
        .dsSurface()
        .accessibilityElement(children: .combine)
    }
}

/// Two columns to scale: now, and after the cleanup. What changes stands out on the second —
/// a solid blue block when space is added, a dashed outline when the library sheds it.
private struct PaywallBeforeAfter: View {
    let before: Int64
    let after: Int64
    let isGrown: Bool

    private static let columnWidth: CGFloat = 112
    /// Room for a label inside the changed part, however small it is.
    private static let smallestChange: CGFloat = 40
    private static let labels: CGFloat = 30

    private var gains: Bool { after > before }
    private var change: Int64 { abs(after - before) }

    var body: some View {
        GeometryReader { geo in
            let full = max(1, geo.size.height - Self.labels)
            let top = Double(max(before, after))
            let changed = max(Self.smallestChange, full * Double(change) / max(1, top))
            // The part both columns share.
            let shared = max(28, full - changed)

            HStack(alignment: .bottom, spacing: DS.Spacing.l) {
                column("Now") {
                    bar(DS.Palette.surfacePressed, height: gains ? shared : full)
                        .overlay { amount(before) }
                }
                column("With Premium") {
                    VStack(spacing: DS.Spacing.xxs) {
                        changeBlock
                            .frame(height: isGrown ? changed - DS.Spacing.xxs : 0)
                            .opacity(isGrown ? 1 : 0)
                        bar(gains ? DS.Palette.surfacePressed : DS.Palette.accent, height: shared)
                            .overlay { if !gains { amount(after, onAccent: true) } }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }

    private func column(_ label: LocalizedStringKey, @ViewBuilder bar: () -> some View) -> some View {
        VStack(spacing: DS.Spacing.xs) {
            bar()
            Text(label)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(height: Self.labels - DS.Spacing.xs)
        }
        .frame(width: Self.columnWidth)
    }

    private func amount(_ bytes: Int64, onAccent: Bool = false) -> some View {
        Text(DS.Format.bytes(bytes))
            .dsFont(DS.Typography.headline)
            .monospacedDigit()
            .foregroundStyle(onAccent ? DS.Palette.onAccent : DS.Palette.textSecondary)
            .lineLimit(1)
            .fixedSize()
    }

    private func bar(_ color: Color, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: min(DS.Radius.m, height / 2), style: .continuous)
            .fill(color)
            .frame(width: Self.columnWidth, height: height)
    }

    private var changeBlock: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
        return ZStack {
            if gains {
                shape.fill(DS.Palette.accent)
            } else {
                shape.strokeBorder(DS.Palette.stroke, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            Text(verbatim: "\(gains ? "+" : "−")\(DS.Format.bytes(change))")
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .foregroundStyle(gains ? DS.Palette.onAccent : DS.Palette.textSecondary)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(width: Self.columnWidth)
        .clipShape(shape)
    }
}

// MARK: - Plans

/// The photos that would go, what Premium does with this library, and the plan.
private struct PaywallPlansPage<Footer: View>: View {
    let numbers: PaywallInsights
    let photos: PaywallPhotos
    @ViewBuilder let footer: () -> Footer

    @State private var isMarked = false

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: DS.Spacing.l) {
                        if !cards.isEmpty {
                            PaywallPhotoFan(cards: cards, width: 92, spread: 0.68, tilt: 7, isMarked: isMarked, markSize: 26)
                                .animation(.spring(response: 0.4, dampingFraction: 0.55), value: isMarked)
                                .frame(height: 142)
                                .dsAppear(index: 0)
                        }
                        Text(numbers.hasFindings ? "Clear all of this in a few taps" : "Clean without limits")
                            .dsFont(DS.Typography.display)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .dsAppear(index: 1)
                        benefits
                            .dsAppear(index: 2)
                    }
                    .padding(.horizontal, DS.Spacing.screen)
                    // Clear of the cross in the corner.
                    .padding(.top, DS.Spacing.xl)
                    .padding(.bottom, DS.Spacing.l)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }

            footer()
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.xs)
                .dsAppear(index: 3)
        }
        .task {
            try? await Task.sleep(for: .seconds(0.6))
            isMarked = true
        }
    }

    /// One of each kind first, so the fan shows the whole variety; five at most.
    private var cards: [PaywallPhotoFan.Card] {
        let samples = numbers.samples
        guard numbers.hasFindings else {
            return photos.available(samples.recent).prefix(5).enumerated().map { index, sample in
                .init(id: index, image: photos.images[sample.picture])
            }
        }
        // The kept frame of the series isn't one to clear.
        let kinds: [([LibraryCleanupEstimate.Sample], isVideo: Bool)] = [
            (photos.available(Array(samples.series.dropFirst())), false),
            (photos.available(samples.videos), true),
            (photos.available(samples.screenshots), false),
            (photos.available(samples.livePhotos), false),
        ]
        var picked: [(LibraryCleanupEstimate.Sample, Bool)] = []
        for round in 0..<3 {
            for kind in kinds where kind.0.indices.contains(round) {
                let sample = kind.0[round]
                if !picked.contains(where: { $0.0.picture == sample.picture }) { picked.append((sample, kind.isVideo)) }
            }
        }
        return picked.prefix(5).enumerated().map { index, item in
            .init(id: index, image: photos.images[item.0.picture], mark: .delete, isVideo: item.1)
        }
    }

    // MARK: Benefits

    private var benefits: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            benefit(
                numbers.extrasCount > 0
                    ? String(localized: "Delete \(numbers.extrasCount) extra photos and videos")
                    : String(localized: "All duplicates and similar photos")
            )
            benefit(
                numbers.compressibleVideos > 0
                    ? String(localized: "Compress \(numbers.compressibleVideos) videos to half the size")
                    : String(localized: "Compress photos and videos without limits")
            )
            benefit(
                // A handful fits the free daily portion anyway.
                numbers.photoCount > SwipeLimits.shared.freeDaily
                    ? String(localized: "Sort \(numbers.photoCount) photos without limits")
                    : String(localized: "No daily limits")
            )
        }
    }

    private func benefit(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.s) {
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(DS.Palette.accentInk)
                .accessibilityHidden(true)
            Text(text)
                .dsFont(DS.Typography.body)
                .fontWeight(.medium)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Previews

#Preview("Находки") {
    PaywallView(source: .onboarding, insights: .onboardingDemo, previewOffer: .demo)
}

#Preview("Находки · тёмная") {
    PaywallView(source: .onboarding, insights: .onboardingDemo, previewOffer: .demo)
        .preferredColorScheme(.dark)
}

#Preview("Чистая галерея") {
    PaywallView(source: .onboarding, insights: .onboardingClean, previewOffer: .demo)
}
