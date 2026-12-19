import Photos
import SwiftUI
import UIKit

/// Everything the free portion doesn't open, as one calm card: how much they'd free,
/// a few of the user's own photos blurred beyond recognition, and a way into Premium.
/// The groups themselves are never listed.
struct SimilarLockedBlock: View {
    let summary: SimilarViewModel.LockedSummary
    let quota: DailySwipeQuota
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                HStack(alignment: .center) {
                    premiumChip
                    Spacer(minLength: DS.Spacing.xs)
                    BlurredCovers(covers: summary.covers)
                }

                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("≈ \(DS.Format.bytes(summary.bytes))")
                        .dsFont(DS.Typography.display)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text("ещё можно освободить")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textSecondary)
                }

                Text(detail)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if quota.isExhausted {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Label(
                            "Сегодня разобрано \(quota.used) из \(quota.limit) · новые \(DS.Format.countdown(to: quota.renewsAt, from: context.date))",
                            systemImage: "clock.fill"
                        )
                    }
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                }

                cta
            }
            .padding(DS.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsSurface(radius: DS.Radius.xl)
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
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
            Text("Премиум")
                .dsFont(DS.Typography.overline)
        }
        .foregroundStyle(DS.Swatch.gold.ink)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 6)
        .background(Capsule().fill(DS.Swatch.gold.soft))
    }

    private var cta: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text("Открыть все")
            Image(systemName: "arrow.right")
        }
        .dsFont(DS.Typography.button)
        .foregroundStyle(DS.Palette.onAccent)
        .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
        .background(Capsule().fill(DS.Palette.accent))
        .padding(.top, DS.Spacing.xxs)
    }
}

// MARK: - Covers

/// A few of the locked groups' best shots as small overlapping tiles, blurred on purpose:
/// real photos, unreadable until opened.
private struct BlurredCovers: View {
    let covers: [SimilarPhoto]

    @State private var images: [String: UIImage] = [:]

    private let side: CGFloat = 40
    private let shape = RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)

    var body: some View {
        HStack(spacing: -DS.Spacing.s) {
            ForEach(Array(covers.prefix(3).enumerated()), id: \.element.id) { index, photo in
                ZStack {
                    DS.Palette.surfaceMuted
                    if let image = images[photo.id] {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: side, height: side)
                            // Functional blur: hides the locked photos' content.
                            .blur(radius: 6, opaque: true)
                            .transition(.opacity)
                    }
                }
                .frame(width: side, height: side)
                .clipShape(shape)
                .overlay(shape.strokeBorder(DS.Palette.surface, lineWidth: DS.Line.emphasis))
                .zIndex(Double(-index))
            }
        }
        .accessibilityHidden(true)
        .task(id: covers.map(\.id)) { await load() }
    }

    private func load() async {
        let size = CGSize(width: 120, height: 120)
        for photo in covers.prefix(3) where images[photo.id] == nil {
            guard let image = await PhotoManager.shared.requestThumbnail(for: photo.asset, targetSize: size, contentMode: .aspectFill) else { continue }
            withAnimation(.easeOut(duration: 0.3)) { images[photo.id] = image }
        }
    }
}
