import Photos
import SwiftUI
import UIKit

/// Everything the free portion doesn't open, as one card: the user's own photos blurred
/// behind frosted glass, how much they'd free, and a way into Premium.
/// The groups themselves are never listed.
struct SimilarLockedBlock: View {
    let summary: SimilarViewModel.LockedSummary
    let quota: DailySwipeQuota
    let action: () -> Void

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                HStack(alignment: .top) {
                    premiumChip
                    Spacer(minLength: 0)
                    lockBadge
                }

                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("≈ \(DS.Format.bytes(summary.bytes))")
                        .font(.system(size: 44, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text("ещё можно освободить")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(.white.opacity(0.9))
                }

                Text(detail)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)

                if quota.isExhausted {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Label(
                            "Сегодня разобрано \(quota.used) из \(quota.limit) · новые \(DS.Format.countdown(to: quota.renewsAt, from: context.date))",
                            systemImage: "clock.fill"
                        )
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                }

                cta
            }
            .padding(DS.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { BlurredMosaic(covers: summary.covers) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.22), lineWidth: 1) }
            .shadow(color: DS.Swatch.lagoon.glow.opacity(0.35), radius: 24, y: 12)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ещё можно освободить примерно \(DS.Format.bytes(summary.bytes)). \(detail). Открыть с Премиум")
        .accessibilityAddTraits(.isButton)
    }

    /// «248 похожих фото в 37 группах».
    private var detail: String {
        let photos = summary.photos.formatted(.number.locale(DS.Format.locale))
        let photoNoun = DS.Format.plural(summary.photos, "похожее фото", "похожих фото", "похожих фото")
        let groupNoun = DS.Format.plural(summary.groups, "группе", "группах", "группах")
        return "Ещё \(photos) \(photoNoun) в \(summary.groups) \(groupNoun) — откройте все с Премиум"
    }

    private var premiumChip: some View {
        HStack(spacing: 6) {
            DSGlyphView(glyph: .gem, size: 14, weight: 0.12, style: AnyShapeStyle(.white))
            Text("Премиум")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(.white)
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 6)
        .background(Capsule().fill(.white.opacity(0.18)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
    }

    private var lockBadge: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .dsGlossy(.gold, radius: 16)
            .rotationEffect(.degrees(-8))
            .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 3)))
    }

    private var cta: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text("Открыть все")
            Image(systemName: "arrow.right")
        }
        .dsFont(DS.Typography.button)
        .foregroundStyle(DS.Palette.Tint.lagoon)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background {
            Capsule()
                .fill(.white)
                .overlay { DSShine(sweep: 1.2, rest: 2.8).clipShape(Capsule()).opacity(0.6) }
        }
        .padding(.top, DS.Spacing.xxs)
    }
}

// MARK: - Mosaic

/// The locked groups' best shots, tiled and blurred — real photos, unreadable on purpose.
private struct BlurredMosaic: View {
    let covers: [SimilarPhoto]

    @State private var images: [String: UIImage] = [:]

    var body: some View {
        GeometryReader { geo in
            let columns = 3
            let rows = 2
            let side = geo.size.width / CGFloat(columns)
            let height = geo.size.height / CGFloat(rows)
            ZStack(alignment: .topLeading) {
                DS.Swatch.lagoon.gradient

                // A few covers repeat to fill every tile — no bare gaps or hard edges.
                ForEach(0..<(covers.isEmpty ? 0 : columns * rows), id: \.self) { index in
                    if let image = images[covers[index % covers.count].id] {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: side, height: height)
                            .clipped()
                            .offset(x: CGFloat(index % columns) * side, y: CGFloat(index / columns) * height)
                            .transition(.opacity)
                    }
                }
            }
            // Oversized so the blur has no soft border to pull in from the edges.
            .scaleEffect(1.3)
            .blur(radius: 30, opaque: true)
            .saturation(1.5)
            .overlay {
                // Brand tint on top keeps white text readable over any photo.
                LinearGradient(
                    colors: [Color(hex: 0x0E8F80).opacity(0.55), Color(hex: 0x0B1F3A).opacity(0.75)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .task(id: covers.map(\.id)) { await load() }
    }

    private func load() async {
        let size = CGSize(width: 120, height: 120)
        for photo in covers.prefix(6) where images[photo.id] == nil {
            guard let image = await PhotoManager.shared.requestThumbnail(for: photo.asset, targetSize: size, contentMode: .aspectFill) else { continue }
            withAnimation(.easeOut(duration: 0.3)) { images[photo.id] = image }
        }
    }
}
