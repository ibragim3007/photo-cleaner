import Photos
import SwiftUI

/// The photo library at a glance: a 3D pie of how much each kind of media weighs
/// and a legend that picks slices. Only the library — no apps, system or free space.
struct StorageBreakdownCard: View {
    let state: LibraryStats.State
    var onRequestAccess: () -> Void = {}

    @State private var selection: String?

    private var breakdown: MediaBreakdown? {
        if case .ready(let breakdown) = state { breakdown } else { nil }
    }

    private func share(_ bytes: Int64, of breakdown: MediaBreakdown) -> String {
        let total = breakdown.totalBytes
        guard total > 0 else { return "0%" }
        let value = Double(bytes) / Double(total) * 100
        if value < 1 && bytes > 0 { return "<1%" }
        if value > 99 && bytes < total { return ">99%" }
        return "\(Int(value.rounded()))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            header
            pie
            legend
        }
        .padding(DS.Spacing.l)
        .dsSurface()
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text("Медиатека")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)

            if let breakdown {
                Text("\(Text(DS.Format.bytes(breakdown.totalBytes)).foregroundStyle(DS.Palette.textPrimary)) \(Text("· \(Self.filesText(breakdown.totalCount))").foregroundStyle(DS.Palette.textTertiary))")
                    .dsFont(DS.Typography.title)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func filesText(_ count: Int) -> String {
        "\(count.formatted(.number.locale(DS.Format.locale))) \(DS.Format.plural(count, "файл", "файла", "файлов"))"
    }

    // MARK: Pie

    private func slices(_ breakdown: MediaBreakdown) -> [DSPie3D.Slice] {
        breakdown.kinds.map { kind in
            let bytes = breakdown.bucket(kind).bytes
            return DSPie3D.Slice(id: "\(kind)", value: Double(bytes), colors: kind.swatch.colors, label: share(bytes, of: breakdown))
        }
    }

    @ViewBuilder
    private var pie: some View {
        if state != .noAccess {
            VStack(spacing: DS.Spacing.s) {
                if let breakdown, breakdown.totalBytes > 0 {
                    DSPie3D(slices: slices(breakdown), selection: $selection)
                        .transition(.opacity)
                    focusCaption(breakdown)
                        .frame(maxWidth: .infinity)
                } else {
                    placeholderPie
                }
            }
            .frame(height: 260, alignment: .top)
        }
    }

    private var placeholderPie: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - 28, 276)
            Ellipse()
                .fill(DS.Palette.surfaceMuted)
                .overlay {
                    if case .scanning = state { DSShine(sweep: 1.2, rest: 0.6).clipShape(Ellipse()) }
                }
                .frame(width: width, height: width * 0.5)
                .frame(maxWidth: .infinity)
                .padding(.top, 18)
        }
        .frame(height: 224)
    }

    private func focusCaption(_ breakdown: MediaBreakdown) -> some View {
        let text: Text
        if let kind = breakdown.kinds.first(where: { "\($0)" == selection }) {
            let bytes = breakdown.bucket(kind).bytes
            text = Text("\(Text(kind.title).foregroundStyle(DS.Palette.textPrimary)) · \(DS.Format.bytes(bytes)) · \(share(bytes, of: breakdown)) медиатеки")
        } else if let top = breakdown.kinds.first {
            text = Text("Тяжелее всего — \(Text(top.title).foregroundStyle(DS.Palette.textPrimary)), \(Text(share(breakdown.bucket(top).bytes, of: breakdown)).foregroundStyle(DS.Palette.textPrimary)) медиатеки")
        } else {
            text = Text("")
        }
        return text
            .dsFont(DS.Typography.callout)
            .foregroundStyle(DS.Palette.textSecondary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .contentTransition(.opacity)
            .animation(DS.Motion.standard, value: selection)
    }

    // MARK: Legend

    @ViewBuilder
    private var legend: some View {
        switch state {
        case .noAccess:
            noAccess
        case .idle, .scanning:
            VStack(spacing: DS.Spacing.xxs) {
                ForEach(MediaBreakdown.Kind.allCases, id: \.self) { kind in
                    row(id: nil, colors: kind.swatch.colors, title: kind.title, detail: "Считаем…", value: "—")
                        .redacted(reason: .placeholder)
                }
                scanningNote
            }
        case .ready(let breakdown):
            VStack(spacing: DS.Spacing.xxs) {
                ForEach(breakdown.kinds, id: \.self) { kind in
                    row(
                        id: "\(kind)",
                        colors: kind.swatch.colors,
                        title: kind.title,
                        detail: kind.countText(breakdown.bucket(kind).count),
                        value: DS.Format.bytes(breakdown.bucket(kind).bytes)
                    )
                }
            }
            .transition(.opacity)
        }
    }

    private func row(id: String?, colors: [Color], title: String, detail: String?, value: String) -> some View {
        let isSelected = id != nil && id == selection
        return Button {
            guard let id else { return }
            DSHaptics.shared.play(.tap)
            withAnimation(DS.Motion.standard) { selection = selection == id ? nil : id }
        } label: {
            HStack(spacing: DS.Spacing.s) {
                Circle()
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1))
                    .frame(width: 10, height: 10)
                    .scaleEffect(isSelected ? 1.3 : 1)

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
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.s + 2, style: .continuous)
                    .fill(DS.Palette.surfaceMuted.opacity(isSelected ? 1 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -DS.Spacing.xs)
        .disabled(id == nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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

// MARK: - Library insights

/// Numbers about the library itself: averages, running time, favorites, how far
/// back it goes, and how much each year weighs.
struct LibraryInsightsCard: View {
    let breakdown: MediaBreakdown

    @State private var revealed = false

    private var stills: MediaBreakdown.Bucket {
        [MediaBreakdown.Kind.photos, .live, .screenshots].reduce(into: MediaBreakdown.Bucket()) {
            $0.count += breakdown.bucket($1).count
            $0.bytes += breakdown.bucket($1).bytes
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            Text("В цифрах")
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.s), GridItem(.flexible())], spacing: DS.Spacing.s) {
                ForEach(Array(stats.enumerated()), id: \.offset) { index, stat in
                    cell(stat)
                        .dsAppear(index: index)
                }
            }

            if !yearRows.isEmpty {
                VStack(alignment: .leading, spacing: DS.Spacing.s) {
                    Text("По годам")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                    VStack(spacing: DS.Spacing.xs) {
                        ForEach(Array(yearRows.enumerated()), id: \.offset) { index, row in
                            yearRow(row, index: index)
                        }
                    }
                }
            }
        }
        .padding(DS.Spacing.l)
        .dsSurface()
        .onAppear {
            withAnimation(DS.Motion.entrance.delay(0.25)) { revealed = true }
        }
    }

    // MARK: Stats

    private struct Stat {
        let value: String
        let title: String
        let swatch: DS.Swatch
    }

    private var stats: [Stat] {
        var result: [Stat] = []
        let stills = stills
        if stills.count > 0 {
            result.append(Stat(value: DS.Format.bytes(stills.bytes / Int64(stills.count)), title: "Средний снимок", swatch: .ocean))
        }
        let videos = breakdown.bucket(.videos)
        if videos.count > 0 {
            result.append(Stat(value: DS.Format.bytes(videos.bytes / Int64(videos.count)), title: "Среднее видео", swatch: .sunset))
            result.append(Stat(value: Self.runningTime(breakdown.videoSeconds), title: "Всех видео подряд", swatch: .grape))
        }
        result.append(Stat(value: breakdown.favorites.formatted(.number.locale(DS.Format.locale)), title: "В избранном", swatch: .gold))
        if let oldest = breakdown.oldest {
            result.append(Stat(value: Self.monthYear.string(from: oldest).capitalized(with: DS.Format.locale), title: "Самый первый снимок", swatch: .lagoon))
        }
        let thisYear = Calendar.current.component(.year, from: .now)
        let fresh = breakdown.years[thisYear]?.count ?? 0
        result.append(Stat(value: fresh.formatted(.number.locale(DS.Format.locale)), title: "Снято в \(thisYear)", swatch: .sky))
        return result
    }

    private func cell(_ stat: Stat) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(stat.value)
                .dsFont(DS.Typography.cardTitle)
                .monospacedDigit()
                .foregroundStyle(stat.swatch.gradient)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(stat.title)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.s)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(DS.Palette.surfaceMuted.opacity(0.6))
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: Years

    private struct YearRow {
        let title: String
        let bucket: MediaBreakdown.Bucket
    }

    /// The six most recent years, older ones folded into «Раньше».
    private var yearRows: [YearRow] {
        let years = breakdown.years.keys.sorted(by: >)
        var rows = years.prefix(6).map { YearRow(title: "\($0)", bucket: breakdown.years[$0]!) }
        let older = years.dropFirst(6).reduce(into: MediaBreakdown.Bucket()) {
            $0.count += breakdown.years[$1]!.count
            $0.bytes += breakdown.years[$1]!.bytes
        }
        if older.count > 0 { rows.append(YearRow(title: "Раньше", bucket: older)) }
        return rows
    }

    private func yearRow(_ row: YearRow, index: Int) -> some View {
        let maxBytes = Double(max(1, yearRows.map(\.bucket.bytes).max() ?? 1))
        return HStack(spacing: DS.Spacing.s) {
            Text(row.title)
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 52, alignment: .leading)

            GeometryReader { geo in
                Capsule()
                    .fill(DS.Swatch.ocean.gradient)
                    .frame(width: revealed ? max(6, geo.size.width * Double(row.bucket.bytes) / maxBytes) : 6)
                    .frame(maxHeight: .infinity)
                    .animation(DS.Motion.entrance.delay(Double(index) * DS.Motion.stagger), value: revealed)
            }
            .frame(height: 10)

            Text(DS.Format.bytes(row.bucket.bytes))
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: 64, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.title): \(DS.Format.bytes(row.bucket.bytes)), \(row.bucket.count) файлов")
    }

    // MARK: Formatting

    private static let monthYear: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = DS.Format.locale
        formatter.dateFormat = "LLLL yyyy"
        return formatter
    }()

    /// "2 ч 14 мин", "38 мин", "меньше минуты".
    private static func runningTime(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        let (h, m) = (minutes / 60, minutes % 60)
        switch (h, m) {
        case (0, 0): return "< 1 мин"
        case (0, _): return "\(m) мин"
        case (_, 0): return "\(h) ч"
        default: return "\(h) ч \(m) мин"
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
