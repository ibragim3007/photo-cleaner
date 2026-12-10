import Photos
import SwiftUI

/// Device storage at a glance: one segmented bar (videos, photos, … the rest, free)
/// and a quiet legend with counts and sizes.
struct StorageBreakdownCard: View {
    let storage: DeviceStorage?
    let state: LibraryStats.State
    var onRequestAccess: () -> Void = {}

    @State private var revealed = false

    private var breakdown: MediaBreakdown? {
        if case .ready(let breakdown) = state { breakdown } else { nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            header
            bar
            legend
        }
        .padding(DS.Spacing.l)
        .dsSurface()
        .onAppear {
            withAnimation(DS.Motion.entrance.delay(0.15)) { revealed = true }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text("Хранилище iPhone")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)

            if let storage {
                Text("\(Text(storage.usedFormatted).foregroundStyle(DS.Palette.textPrimary)) \(Text("из \(DS.Format.bytes(storage.total))").foregroundStyle(DS.Palette.textTertiary))")
                    .dsFont(DS.Typography.title)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Bar

    private struct Segment: Identifiable {
        let id: String
        let bytes: Int64
        let fill: AnyShapeStyle
    }

    /// Media first (heaviest first), then everything else on the device, then free space.
    private var segments: [Segment] {
        guard let storage, storage.total > 0 else { return [] }
        var result: [Segment] = []
        var media: Int64 = 0
        if let breakdown {
            // With «Оптимизация хранилища» originals may live in iCloud: never claim more than is used.
            let scale = min(1, Double(storage.used) / Double(max(1, breakdown.totalBytes)))
            for kind in breakdown.kinds {
                let bytes = Int64(Double(breakdown.bucket(kind).bytes) * scale)
                media += bytes
                result.append(Segment(id: "\(kind)", bytes: bytes, fill: AnyShapeStyle(kind.swatch.gradient)))
            }
        }
        result.append(Segment(id: "other", bytes: max(0, storage.used - media), fill: AnyShapeStyle(DS.Palette.textTertiary.opacity(0.55))))
        return result
    }

    private var bar: some View {
        GeometryReader { geo in
            let total = Double(max(1, storage?.total ?? 1))
            let gap: CGFloat = 2
            let visible = segments.filter { $0.bytes > 0 }
            HStack(spacing: gap) {
                ForEach(visible) { segment in
                    let width = max(4, geo.size.width * Double(segment.bytes) / total - gap)
                    Rectangle()
                        .fill(segment.fill)
                        .frame(width: revealed ? width : 0)
                }
                Spacer(minLength: 0)
            }
            .overlay {
                if case .scanning = state { DSShine(sweep: 1.2, rest: 0.6) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.surfaceMuted)
            .clipShape(Capsule())
            .animation(DS.Motion.entrance, value: breakdown)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    // MARK: Legend

    @ViewBuilder
    private var legend: some View {
        switch state {
        case .noAccess:
            noAccess
        case .idle, .scanning:
            VStack(spacing: DS.Spacing.s) {
                ForEach(MediaBreakdown.Kind.allCases, id: \.self) { kind in
                    row(dot: AnyShapeStyle(kind.swatch.gradient), title: kind.title, detail: "Считаем…", value: "—")
                        .redacted(reason: .placeholder)
                }
                scanningNote
            }
        case .ready(let breakdown):
            VStack(spacing: DS.Spacing.s) {
                ForEach(breakdown.kinds, id: \.self) { kind in
                    let bucket = breakdown.bucket(kind)
                    row(
                        dot: AnyShapeStyle(kind.swatch.gradient),
                        title: kind.title,
                        detail: kind.countText(bucket.count),
                        value: DS.Format.bytes(bucket.bytes)
                    )
                }
                restRows(media: breakdown.totalBytes)
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private func restRows(media: Int64) -> some View {
        if let storage {
            Divider().overlay(DS.Palette.hairline)
            row(
                dot: AnyShapeStyle(DS.Palette.textTertiary.opacity(0.55)),
                title: "Приложения и система",
                detail: nil,
                value: DS.Format.bytes(max(0, storage.used - min(media, storage.used)))
            )
            row(
                dot: AnyShapeStyle(DS.Palette.surfaceMuted),
                title: "Свободно",
                detail: nil,
                value: storage.freeFormatted
            )
        }
    }

    private func row(dot: AnyShapeStyle, title: String, detail: String?, value: String) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Circle()
                .fill(dot)
                .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1))
                .frame(width: 10, height: 10)

            Text(title)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textPrimary)

            if let detail {
                Text(detail)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .monospacedDigit()
                    .lineLimit(1)
            }

            Spacer(minLength: DS.Spacing.xs)

            Text(value)
                .dsFont(DS.Typography.callout)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private var scanningNote: some View {
        HStack(spacing: DS.Spacing.xs) {
            ProgressView()
                .controlSize(.mini)
            Text(scanningText)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, DS.Spacing.xxs)
    }

    private var scanningText: String {
        if case .scanning(let progress) = state, progress > 0 {
            return "Считаем медиатеку · \(Int((progress * 100).rounded()))%"
        }
        return "Считаем медиатеку…"
    }

    private var noAccess: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Text("Разрешите доступ к фото, чтобы увидеть, сколько места занимают снимки и видео")
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Разрешить доступ", action: onRequestAccess)
                .dsFont(DS.Typography.button)
                .foregroundStyle(DS.Palette.accent)
        }
    }
}

// MARK: - Heaviest

/// A horizontal strip of the heaviest photos and videos, each with its size.
struct HeaviestMediaStrip: View {
    let items: [MediaBreakdown.Item]

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: DS.Spacing.s) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    tile(item)
                        .dsAppear(index: index)
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.vertical, DS.Spacing.xs)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func tile(_ item: MediaBreakdown.Item) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
        return VideoThumbnail(asset: item.asset, pixelSide: 300)
            .frame(width: 104, height: 136)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(DS.Format.bytes(item.bytes))
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(DS.Spacing.xs)
            }
            .overlay(alignment: .topTrailing) {
                if item.isVideo {
                    Text(DS.Format.duration(item.asset.duration))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(.black.opacity(0.35)))
                        .padding(6)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(DS.Palette.hairline, lineWidth: 1))
            .shadow(color: DS.Palette.shadow, radius: 10, y: 4)
            .accessibilityElement()
            .accessibilityLabel("\(item.isVideo ? "Видео" : "Фото"), \(DS.Format.bytes(item.bytes))")
    }
}
