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
                    .foregroundStyle(.white)
                    .frame(minWidth: 36, minHeight: 36)
                    .padding(.horizontal, videos.count > 9 ? 6 : 0)
                    .background(Capsule().fill(DS.Swatch.grape.gradient))
                    .overlay(Capsule().strokeBorder(.white, lineWidth: 3))
                    .shadow(color: DS.Swatch.grape.glow.opacity(0.45), radius: 8, y: 4)
                    .offset(x: cardSize.width / 2 + 4, y: cardSize.height / 2 - 6)
                    .zIndex(10)
            }
        }
        .frame(height: cardSize.height + 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Выбрано видео: \(videos.count)")
    }

    private func card(_ video: LibraryVideo) -> some View {
        VideoThumbnail(asset: video.asset, pixelSide: 420)
            .frame(width: cardSize.width, height: cardSize.height)
            .overlay(alignment: .bottomLeading) {
                Text(DS.Format.duration(video.duration))
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 3)
                    .padding(DS.Spacing.xs)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .strokeBorder(.white, lineWidth: 3)
            }
            .shadow(color: Color(hex: 0x14184A).opacity(0.25), radius: 14, y: 8)
    }
}

// MARK: - Size comparison

/// "Сейчас / После" bars with the expected saving as the headline.
struct SizeComparisonCard: View {
    let before: Int64
    let after: Int64
    var isEstimate = true
    var swatch: DS.Swatch = .grape

    private var saved: Int64 { max(0, before - after) }
    private var share: Double { before > 0 ? Double(saved) / Double(before) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text(isEstimate ? "Освободится" : "Сэкономлено")
                        .dsFont(DS.Typography.overline)
                        .foregroundStyle(DS.Palette.textSecondary)
                    Text((isEstimate && saved > 0 ? "≈ " : "") + DS.Format.bytes(saved))
                        .dsFont(DS.Typography.display)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(saved)))
                        .foregroundStyle(saved > 0 ? AnyShapeStyle(swatch.gradient) : AnyShapeStyle(DS.Palette.textTertiary))
                }
                Spacer(minLength: DS.Spacing.s)
                if share >= 0.01 {
                    Text(DS.Format.reduction(share))
                        .dsFont(DS.Typography.headline)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: share))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.s)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(DS.Swatch.keep.gradient))
                        .shadow(color: DS.Swatch.keep.glow.opacity(0.35), radius: 6, y: 3)
                        .transition(.scale.combined(with: .opacity))
                }
            }

            VStack(spacing: DS.Spacing.s) {
                bar(title: "Сейчас", bytes: before, fraction: 1, style: AnyShapeStyle(DS.Palette.textTertiary.opacity(0.55)))
                bar(
                    title: "После",
                    bytes: after,
                    fraction: before > 0 ? Double(after) / Double(before) : 1,
                    style: AnyShapeStyle(swatch.gradient)
                )
            }
        }
        .padding(DS.Spacing.l)
        .dsSurface()
        .animation(DS.Motion.standard, value: after)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Сейчас \(DS.Format.bytes(before)), после \(DS.Format.bytes(after)), освободится \(DS.Format.bytes(saved))")
    }

    private func bar(title: String, bytes: Int64, fraction: Double, style: AnyShapeStyle) -> some View {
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
            }
            GeometryReader { geo in
                Capsule()
                    .fill(DS.Palette.surfaceMuted)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(style)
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
    var swatch: DS.Swatch = .grape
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
        .accessibilityHint(opensComparison ? "Сравнить до и после" : "")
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
        case .skipped: "Уже сжато оптимально"
        case .failed(let reason): reason
        case .cancelled: "Отменено"
        default: DS.Format.bytes(job.video.bytes)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch job.state {
        case .done:
            let share = Double(job.savedBytes) / Double(max(1, job.video.bytes))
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
                    .overlay(alignment: .trailing) {
                        // The copy's half gets a faint tint, so the split reads at a glance.
                        GeometryReader { geo in
                            DS.Swatch.grape.gradient.opacity(0.18)
                                .frame(width: geo.size.width / 2)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }

                Rectangle()
                    .fill(.white)
                    .frame(width: 2.5)
                    .shadow(color: .black.opacity(0.35), radius: 3)

                DSGlyphView(glyph: .compare, size: 20, weight: 0.1, color: .white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(DS.Swatch.grape.gradient))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                    .shadow(color: DS.Swatch.grape.glow.opacity(0.5), radius: 10, y: 4)
            }
            .overlay(alignment: .topLeading) { tag("До", accent: false) }
            .overlay(alignment: .topTrailing) { tag("После", accent: true) }
            .frame(height: 150)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: DS.Radius.l, topTrailingRadius: DS.Radius.l, style: .continuous))

            HStack(spacing: DS.Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Сравните качество")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(count > 1
                         ? "Оригинал и сжатая копия рядом · \(count) видео"
                         : "Оригинал и сжатая копия рядом, кадр в кадр")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: DS.Spacing.xs)
                Image(systemName: "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(DS.Swatch.grape.gradient))
                    .shadow(color: DS.Swatch.grape.glow.opacity(0.4), radius: 6, y: 3)
            }
            .padding(DS.Spacing.m)
        }
        .dsSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Сравнить качество до и после")
        .accessibilityAddTraits(.isButton)
    }

    private func tag(_ title: String, accent: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 4)
            .background {
                if accent {
                    Capsule().fill(DS.Swatch.grape.gradient.opacity(0.85))
                } else {
                    Capsule().fill(.black.opacity(0.35))
                }
            }
            .background(.ultraThinMaterial, in: Capsule())
            .padding(DS.Spacing.xs)
    }
}
