import Photos
import SwiftUI

// MARK: - Thumbnail

/// Library thumbnail that fills its frame; fades in when loaded.
struct VideoThumbnail: View {
    let asset: PHAsset
    var pixelSide: CGFloat = 320

    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(DS.Palette.surfaceMuted)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: asset.localIdentifier) {
                let loaded = await PhotoManager.shared.requestGridThumbnail(
                    for: asset,
                    targetSize: CGSize(width: pixelSide, height: pixelSide)
                )
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Fanned stack

/// Up to three selected videos as a loose fan of framed cards, with a count badge.
struct VideoFan: View {
    let videos: [LibraryVideo]
    var cardSize = CGSize(width: 112, height: 150)

    private let rotations: [Double] = [0, -9, 9]
    private let offsets: [CGFloat] = [0, -44, 44]

    var body: some View {
        let shown = Array(videos.prefix(3).enumerated())
        ZStack {
            ForEach(shown.reversed(), id: \.element.id) { index, video in
                card(video)
                    .rotationEffect(.degrees(rotations[index]), anchor: .bottom)
                    .offset(x: offsets[index], y: index == 0 ? 0 : 8)
                    .scaleEffect(index == 0 ? 1 : 0.92)
                    .zIndex(Double(3 - index))
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            if videos.count > 0 {
                Text("\(videos.count)")
                    .dsFont(DS.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DS.Palette.onAccent)
                    .frame(minWidth: 36, minHeight: 36)
                    .padding(.horizontal, videos.count > 9 ? 6 : 0)
                    .background(Capsule().fill(DS.Palette.accent))
                    // A ring in the screen color cuts the badge out of the cards behind it.
                    .overlay(Capsule().strokeBorder(DS.Palette.background, lineWidth: 3))
                    .offset(x: cardSize.width / 2 + 4, y: cardSize.height / 2 - 6)
                    .zIndex(10)
            }
        }
        .frame(height: cardSize.height + 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(videos.count) videos selected")
    }

    private func card(_ video: LibraryVideo) -> some View {
        VideoThumbnail(asset: video.asset, pixelSide: 420)
            .frame(width: cardSize.width, height: cardSize.height)
            .overlay(alignment: .bottomLeading) {
                Text(DS.Format.duration(video.duration))
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textOnColor)
                    .padding(.horizontal, DS.Spacing.xs)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(DS.Palette.scrim))
                    .padding(DS.Spacing.xs)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
            // A ring in the screen color keeps the fanned cards apart — no shadow needed.
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .strokeBorder(DS.Palette.background, lineWidth: 3)
            }
    }
}

// MARK: - Size comparison

/// "Сейчас / После" bars with the expected saving as the headline.
struct SizeComparisonCard: View {
    let before: Int64
    let after: Int64
    var isEstimate = true
    /// The estimate is still being measured: the figures wait as placeholders, so none is corrected on sight.
    var isCounting = false
    var swatch: DS.Swatch = .ocean

    private var saved: Int64 { max(0, before - after) }
    private var share: Double { before > 0 ? Double(saved) / Double(before) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text(isEstimate ? "Will free up" : "Saved")
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Palette.textSecondary)
                    Text((isEstimate && saved > 0 ? "≈ " : "") + DS.Format.bytes(saved))
                        .dsFont(DS.Typography.display)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(saved)))
                        .foregroundStyle(saved > 0 && !isCounting ? swatch.ink : DS.Palette.textTertiary)
                        .redacted(reason: isCounting ? .placeholder : [])
                }
                Spacer(minLength: DS.Spacing.s)
                if share >= 0.01, !isCounting {
                    Text(DS.Format.reduction(share))
                        .dsFont(DS.Typography.headline)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: share))
                        .foregroundStyle(DS.Swatch.keep.ink)
                        .padding(.horizontal, DS.Spacing.s)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(DS.Swatch.keep.soft))
                        .transition(.scale.combined(with: .opacity))
                }
            }

            VStack(spacing: DS.Spacing.s) {
                bar(title: "Now", bytes: before, fraction: 1, color: DS.Palette.textTertiary)
                bar(
                    title: "After",
                    bytes: after,
                    fraction: before > 0 && !isCounting ? Double(after) / Double(before) : 0,
                    color: isCounting ? .clear : swatch.fill,
                    isPlaceholder: isCounting
                )
            }
        }
        .padding(DS.Spacing.l)
        .dsSurface()
        .animation(DS.Motion.standard, value: after)
        .animation(DS.Motion.standard, value: isCounting)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isCounting
            ? Text("Counting…")
            : Text("Now \(DS.Format.bytes(before)), after \(DS.Format.bytes(after)), frees up \(DS.Format.bytes(saved))"))
    }

    private func bar(title: LocalizedStringKey, bytes: Int64, fraction: Double, color: Color, isPlaceholder: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                Spacer()
                Text(DS.Format.bytes(bytes))
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(bytes)))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .redacted(reason: isPlaceholder ? .placeholder : [])
            }
            GeometryReader { geo in
                Capsule()
                    .fill(DS.Palette.surfaceMuted)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(color)
                            .frame(width: max(10, geo.size.width * min(max(fraction, 0), 1)))
                    }
            }
            .frame(height: 10)
        }
    }
}

// MARK: - Feature row

/// Custom glyph badge + title + supporting line.
struct CompressFeatureRow: View {
    let glyph: DSGlyph
    let title: String
    let detail: String
    var swatch: DS.Swatch = .ocean
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            DSGlyphBadge(glyph: glyph, swatch: swatch, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dsFont(DS.Typography.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: DS.Spacing.xs)
            if let trailing {
                Text(trailing)
                    .dsFont(DS.Typography.callout)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DS.Palette.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Job row

/// One video in the result list: thumbnail, details and before → after.
struct CompressJobRow: View {
    let job: CompressJob
    /// The row opens the before/after comparison.
    var opensComparison = false
    /// The row says how far its own video is.
    var showsPercent = true

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            VideoThumbnail(asset: job.video.asset, pixelSide: 160)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("\(DS.Format.duration(job.video.duration)) · \(resolution)")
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
            if opensComparison {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(opensComparison ? Text("Compare before and after") : Text(verbatim: ""))
    }

    private var resolution: String {
        let source = DS.Format.resolution(shortSide: job.video.shortSide)
        guard case .done = job.state, let output = job.outputShortSide else { return source }
        let target = DS.Format.resolution(shortSide: output)
        return target == source ? source : "\(source) → \(target)"
    }

    private var subtitle: String {
        switch job.state {
        case .done(let newBytes): "\(DS.Format.bytes(job.video.bytes)) → \(DS.Format.bytes(newBytes))"
        case .skipped: String(localized: "Already optimally compressed")
        case .failed(let reason): reason
        case .cancelled: String(localized: "Cancelled")
        // Live states, while the run's list is on screen.
        case .waiting: "\(DS.Format.bytes(job.video.bytes)) · \(String(localized: "Queued"))"
        case .downloading(let p) where p > 0: String(localized: "Downloading from iCloud · \(Int(p * 100))%")
        case .downloading: String(localized: "Preparing videos…")
        case .compressing where showsPercent: String(localized: "Compressing · \(Int(job.progress * 100))%")
        case .compressing: String(localized: "Compressing…")
        case .saving: String(localized: "Saving to your library…")
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch job.state {
        case .downloading, .compressing, .saving:
            CompressJobProgress(progress: job.progress)
        case .done:
            let share = Double(job.savedBytes) / Double(max(1, job.video.bytes))
            Text(DS.Format.reduction(share))
                .dsFont(DS.Typography.caption)
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundStyle(DS.Swatch.keep.ink)
                .padding(.horizontal, DS.Spacing.xs)
                .padding(.vertical, DS.Spacing.xxs)
                .background(Capsule().fill(DS.Swatch.keep.soft))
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

// MARK: - Job progress

/// Small ring at the end of a job row while that job runs.
struct CompressJobProgress: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(DS.Palette.surfaceMuted, lineWidth: 3)
            Circle()
                .trim(from: 0, to: max(0.03, progress))
                .stroke(DS.Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: progress)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

// MARK: - Compare teaser

/// Invitation to check the quality: the video split down the middle with the
/// divider handle, as the comparison will show it.
struct VideoCompareTeaser: View {
    let job: CompressJob
    var count: Int = 1

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VideoThumbnail(asset: job.video.asset, pixelSide: 600)

                Rectangle()
                    .fill(DS.Palette.textOnColor)
                    .frame(width: 2)

                DSGlyphView(glyph: .compare, size: 20, weight: 0.1, color: DS.Palette.onAccent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(DS.Palette.accent))
                    .overlay(Circle().strokeBorder(DS.Palette.textOnColor, lineWidth: 2))
            }
            .overlay(alignment: .topLeading) { tag("Before", accent: false) }
            .overlay(alignment: .topTrailing) { tag("After", accent: true) }
            .frame(height: 150)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: DS.Radius.l, topTrailingRadius: DS.Radius.l, style: .continuous))

            HStack(spacing: DS.Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Compare the quality")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(count > 1
                         ? "Original and compressed copy side by side · \(count) videos"
                         : "Original and compressed copy side by side, frame by frame")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: DS.Spacing.xs)
                Image(systemName: "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(DS.Palette.onAccent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(DS.Palette.accent))
            }
            .padding(DS.Spacing.m)
        }
        .dsSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Compare quality before and after")
        .accessibilityAddTraits(.isButton)
    }

    private func tag(_ title: LocalizedStringKey, accent: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(accent ? DS.Palette.onAccent : DS.Palette.textOnColor)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 4)
            .background(Capsule().fill(accent ? DS.Palette.accent : DS.Palette.scrim))
            .padding(DS.Spacing.xs)
    }
}
