import SwiftUI
import Photos

// MARK: - Model

/// The period to sort next and a handful of its photos — the likeliest junk first,
/// so the card shows why it's worth going on.
nonisolated struct SwipeNextPreview: @unchecked Sendable, Equatable {
    struct Shot: Identifiable, Equatable {
        let asset: PHAsset
        /// "Скриншот", "Размытое"… — `nil` for an ordinary photo.
        let tag: String?
        var id: String { asset.localIdentifier }
    }

    let period: SwipePeriod
    /// Photos still waiting in it.
    let remaining: Int
    /// Screenshots and photos the junk scanner flagged.
    let junkCount: Int
    let shots: [Shot]

    static let shotCount = 4

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.period == rhs.period && lhs.remaining == rhs.remaining && lhs.shots.map(\.id) == rhs.shots.map(\.id)
    }

    /// Run off the main actor, keeping the caller's cancellation state.
    @concurrent
    static func load(_ period: SwipePeriod, excluding handled: Set<String>) async -> SwipeNextPreview? {
        guard !Task.isCancelled, let interval = period.interval() else { return nil }
        let options = PHFetchOptions()
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue),
            NSPredicate(format: "creationDate >= %@ AND creationDate < %@", interval.start as NSDate, interval.end as NSDate),
        ])
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        var assets: [PHAsset] = []
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, stop in
            if Task.isCancelled {
                stop.pointee = true
                return
            }
            if !handled.contains(asset.localIdentifier) { assets.append(asset) }
        }
        guard !Task.isCancelled, !assets.isEmpty else { return nil }

        let cache = JunkCache.load()
        var junk: [Shot] = []
        var screenshots: [Shot] = []
        for asset in assets {
            guard !Task.isCancelled else { return nil }
            let modified = asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0
            if let metrics = cache.entries[asset.localIdentifier], metrics.modified == modified,
               let category = JunkScanner.category(of: metrics) {
                junk.append(Shot(asset: asset, tag: category.shortTag))
            } else if asset.mediaSubtypes.contains(.photoScreenshot) {
                screenshots.append(Shot(asset: asset, tag: "Скриншот"))
            }
        }

        // Junk, then screenshots, then the newest of the rest to fill the row.
        var shots = Array((junk + screenshots).prefix(shotCount))
        if shots.count < shotCount {
            let taken = Set(shots.map(\.id))
            let rest = assets.lazy.filter { !taken.contains($0.localIdentifier) }.prefix(shotCount - shots.count)
            shots += rest.map { Shot(asset: $0, tag: nil) }
        }
        return SwipeNextPreview(
            period: period,
            remaining: assets.count,
            junkCount: junk.count + screenshots.count,
            shots: shots
        )
    }
}

private extension JunkCategory {
    nonisolated var shortTag: String {
        switch self {
        case .blurry: "Размытое"
        case .dark: "Тёмное"
        case .empty: "Пустое"
        }
    }
}

// MARK: - Card

/// «Дальше»: the next period with a row of its photos, junk up front.
///
///  ┌──────────────────────────────────────┐
///  │ ДАЛЬШЕ                               │
///  │ Март 2019                       (→)  │
///  │ 120 фото · 14 похожи на мусор        │
///  │ ┌────┐┌────┐┌────┐┌────┐             │
///  │ │скрин││разм││    ││ +116│           │
///  │ └────┘└────┘└────┘└────┘             │
///  └──────────────────────────────────────┘
struct SwipeNextPeriodCard: View {
    let preview: SwipeNextPreview
    let thumbnail: (PHAsset, CGSize) async -> UIImage?
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous) }
    private var swatch: DS.Swatch { .ocean }
    private var hidden: Int { max(0, preview.remaining - preview.shots.count) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                HStack(alignment: .center, spacing: DS.Spacing.s) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("Дальше")
                            .dsFont(DS.Typography.overline)
                            .foregroundStyle(DS.Palette.textSecondary)
                        Text(preview.period.title)
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .lineLimit(1)
                        figure
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    arrow
                }

                HStack(spacing: DS.Spacing.xs) {
                    ForEach(Array(preview.shots.enumerated()), id: \.element.id) { index, shot in
                        let isLast = index == preview.shots.count - 1
                        NextShotTile(shot: shot, more: isLast ? hidden : 0, thumbnail: thumbnail)
                    }
                    // Keep tiles the same width when the period has fewer than four photos.
                    ForEach(preview.shots.count..<SwipeNextPreview.shotCount, id: \.self) { _ in
                        Color.clear.aspectRatio(1, contentMode: .fit)
                    }
                }
            }
            .padding(DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.xxs)
            .background {
                if colorScheme == .dark {
                    shape.fill(
                        LinearGradient(
                            colors: [swatch.halo.opacity(0.16), swatch.halo.opacity(0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .dsSurface(radius: DS.Radius.l, fill: colorScheme == .dark ? DS.Palette.surfaceMuted : DS.Palette.surface)
            .overlay {
                if colorScheme == .dark {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [DS.Palette.accent.opacity(0.7), .white.opacity(0.14), .white.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
                }
            }
            .dsGlow(color: colorScheme == .dark ? swatch.glow.opacity(0.22) : .clear, radius: 18, y: 6)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Дальше: \(preview.period.title), \(detailText)")
        .accessibilityHint("Начать разбор этого периода")
        .accessibilityAddTraits(.isButton)
    }

    private var remainingText: String {
        "\(preview.remaining.formatted(.number.locale(DS.Format.locale))) фото"
    }

    private var junkText: String? {
        guard preview.junkCount > 0 else { return nil }
        let n = preview.junkCount
        return "\(n.formatted(.number.locale(DS.Format.locale))) \(n.ruPlural("похоже", "похожи", "похожи")) на мусор"
    }

    private var detailText: String {
        [remainingText, junkText].compactMap { $0 }.joined(separator: ", ")
    }

    private var figure: some View {
        let lead = Text(remainingText).foregroundStyle(DS.Palette.textSecondary)
        let line: Text
        if let junkText {
            let junk = Text(junkText).fontWeight(.semibold).foregroundStyle(DS.Palette.Tint.delete)
            line = Text("\(lead)  ·  \(junk)")
        } else {
            line = Text("\(lead)  ·  ждут разбора").foregroundStyle(DS.Palette.textSecondary)
        }
        return line
            .dsFont(DS.Typography.callout)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(Circle().fill(swatch.gradient))
            .dsGlow(color: swatch.glow.opacity(0.4), radius: 8, y: 3)
            .accessibilityHidden(true)
    }
}

/// One square photo; a junk tag in the corner, or "+N" over the last one.
private struct NextShotTile: View {
    let shot: SwipeNextPreview.Shot
    let more: Int
    let thumbnail: (PHAsset, CGSize) async -> UIImage?

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous) }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .background(DS.Palette.surface.opacity(0.6))
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .overlay {
                if more > 0 {
                    ZStack {
                        Rectangle().fill(.black.opacity(0.45))
                        Text("+\(more.formatted(.number.locale(DS.Format.locale)))")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .padding(.horizontal, DS.Spacing.xxs)
                            .foregroundStyle(.white)
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let tag = shot.tag, more == 0 {
                    Text(tag)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(DS.Swatch.delete.gradient))
                        .padding(DS.Spacing.xxs)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: 1) }
            .task(id: shot.id) {
                let side: CGFloat = 90 * displayScale
                let loaded = await thumbnail(shot.asset, CGSize(width: side, height: side))
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

private extension Int {
    /// Russian plural: 1 фото «похоже», 2–4 и 5+ — «похожи».
    func ruPlural(_ one: String, _ few: String, _ many: String) -> String {
        let n = abs(self) % 100
        if (11...14).contains(n) { return many }
        switch n % 10 {
        case 1: return one
        case 2...4: return few
        default: return many
        }
    }
}
