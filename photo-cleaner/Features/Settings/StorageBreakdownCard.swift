import Photos
import SwiftUI

/// The photo library at a glance: a flat stacked bar of how much each kind of media weighs
/// and a legend that picks segments. Only the library — no apps or system; the device's
/// free space is just a small line under the title (Home's header shows what's left to clean).
struct StorageBreakdownCard: View {
    let state: LibraryStats.State
    var device: DeviceStorage?
    var onRequestAccess: () -> Void = {}

    @State private var selection: String?

    private var breakdown: MediaBreakdown? {
        if case .ready(let breakdown) = state { breakdown } else { nil }
    }

    private func share(_ bytes: Int64, of breakdown: MediaBreakdown) -> String {
        breakdown.shareText(bytes)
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
            Text("Library")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)

            if let breakdown {
                Text("\(Text(DS.Format.bytes(breakdown.totalBytes)).foregroundStyle(DS.Palette.textPrimary)) \(Text("· \(Self.filesText(breakdown.totalCount))").foregroundStyle(DS.Palette.textTertiary))")
                    .dsFont(DS.Typography.title)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            if let device {
                Text("\(device.freeFormatted) of \(DS.Format.bytes(device.total)) free on iPhone")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func filesText(_ count: Int) -> String {
        String(localized: "\(count) files")
    }

    // MARK: Bar

    /// One flat stacked bar: each kind of media is a solid segment sized by its weight.
    @ViewBuilder
    private var pie: some View {
        if state != .noAccess {
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                if let breakdown, breakdown.totalBytes > 0 {
                    segmentBar(breakdown)
                        .transition(.opacity)
                    focusCaption(breakdown)
                } else {
                    Capsule()
                        .fill(DS.Palette.surfaceMuted)
                        .frame(height: Self.barHeight)
                }
            }
        }
    }

    private static let barHeight: CGFloat = 14

    private func segmentBar(_ breakdown: MediaBreakdown) -> some View {
        let kinds = breakdown.kinds.filter { breakdown.bucket($0).bytes > 0 }
        let total = Double(max(1, kinds.reduce(Int64(0)) { $0 + breakdown.bucket($1).bytes }))
        let gap: CGFloat = 2
        return GeometryReader { geo in
            let usable = max(0, geo.size.width - gap * CGFloat(max(0, kinds.count - 1)))
            HStack(spacing: gap) {
                ForEach(kinds, id: \.self) { kind in
                    let id = "\(kind)"
                    let isDimmed = selection != nil && selection != id
                    Rectangle()
                        .fill(kind.swatch.fill)
                        .opacity(isDimmed ? DS.Opacity.disabled : 1)
                        .frame(width: max(3, usable * CGFloat(breakdown.bucket(kind).bytes) / CGFloat(total)))
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(id) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: Self.barHeight)
        .clipShape(Capsule())
        .animation(DS.Motion.standard, value: selection)
        .accessibilityHidden(true)
    }

    private func toggle(_ id: String) {
        DSHaptics.shared.play(.tap)
        withAnimation(DS.Motion.standard) { selection = selection == id ? nil : id }
    }

    private func focusCaption(_ breakdown: MediaBreakdown) -> some View {
        let text: Text
        if let kind = breakdown.kinds.first(where: { "\($0)" == selection }) {
            let bytes = breakdown.bucket(kind).bytes
            text = Text("\(Text(kind.title).foregroundStyle(DS.Palette.textPrimary)) · \(DS.Format.bytes(bytes)) · \(share(bytes, of: breakdown)) of library")
        } else if let top = breakdown.kinds.first {
            text = Text("Largest: \(Text(top.title).foregroundStyle(DS.Palette.textPrimary)), \(Text(share(breakdown.bucket(top).bytes, of: breakdown)).foregroundStyle(DS.Palette.textPrimary)) of library")
        } else {
            text = Text("")
        }
        return text
            .dsFont(DS.Typography.callout)
            .foregroundStyle(DS.Palette.textSecondary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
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
                    row(id: nil, color: kind.swatch.fill, title: kind.title, detail: String(localized: "Counting…"), value: "—")
                        .redacted(reason: .placeholder)
                }
                scanningNote
            }
        case .ready(let breakdown):
            VStack(spacing: DS.Spacing.xxs) {
                ForEach(breakdown.kinds, id: \.self) { kind in
                    row(
                        id: "\(kind)",
                        color: kind.swatch.fill,
                        title: kind.title,
                        detail: kind.countText(breakdown.bucket(kind).count),
                        value: DS.Format.bytes(breakdown.bucket(kind).bytes)
                    )
                }
            }
            .transition(.opacity)
        }
    }

    private func row(id: String?, color: Color, title: String, detail: String?, value: String) -> some View {
        let isSelected = id != nil && id == selection
        return Button {
            guard let id else { return }
            toggle(id)
        } label: {
            HStack(spacing: DS.Spacing.s) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(color)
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
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .fill(isSelected ? DS.Palette.surfaceMuted : Color.clear)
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
            return String(localized: "Counting your library · \(Int((progress * 100).rounded()))%")
        }
        return String(localized: "Counting your library…")
    }

    private var noAccess: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Text("Allow photo access to see how much space your photos and videos take up")
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Allow Access", action: onRequestAccess)
                .dsFont(DS.Typography.button)
                .foregroundStyle(DS.Palette.accentInk)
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
            Text("By the Numbers")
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
                    Text("By Year")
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
            result.append(Stat(value: DS.Format.bytes(stills.bytes / Int64(stills.count)), title: String(localized: "Average photo"), swatch: .ocean))
        }
        let videos = breakdown.bucket(.videos)
        if videos.count > 0 {
            result.append(Stat(value: DS.Format.bytes(videos.bytes / Int64(videos.count)), title: String(localized: "Average video"), swatch: .sunset))
            result.append(Stat(value: Self.runningTime(breakdown.videoSeconds), title: String(localized: "All videos back to back"), swatch: .grape))
        }
        result.append(Stat(value: breakdown.favorites.formatted(.number.locale(DS.Format.locale)), title: String(localized: "Favorites"), swatch: .gold))
        if let oldest = breakdown.oldest {
            result.append(Stat(value: Self.monthYear.string(from: oldest).capitalized(with: DS.Format.locale), title: String(localized: "Very first photo"), swatch: .lagoon))
        }
        let thisYear = Calendar.current.component(.year, from: .now)
        let fresh = breakdown.years[thisYear]?.count ?? 0
        result.append(Stat(value: fresh.formatted(.number.locale(DS.Format.locale)), title: String(localized: "Taken in \(String(thisYear))"), swatch: .sky))
        return result
    }

    private func cell(_ stat: Stat) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(stat.value)
                .dsFont(DS.Typography.cardTitle)
                .monospacedDigit()
                .foregroundStyle(stat.swatch.ink)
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
                .fill(DS.Palette.surfaceMuted)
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
        if older.count > 0 { rows.append(YearRow(title: String(localized: "Earlier"), bucket: older)) }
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
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.Palette.surfaceMuted)
                    Capsule()
                        .fill(DS.Palette.accent)
                        .frame(width: revealed ? max(6, geo.size.width * Double(row.bucket.bytes) / maxBytes) : 6)
                }
                .animation(DS.Motion.entrance.delay(Double(index) * DS.Motion.stagger), value: revealed)
            }
            .frame(height: 8)

            Text(DS.Format.bytes(row.bucket.bytes))
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: 64, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.title): \(DS.Format.bytes(row.bucket.bytes)), \(row.bucket.count) files")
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
        case (0, 0): return String(localized: "< 1 min")
        case (0, _): return String(localized: "\(m) min")
        case (_, 0): return String(localized: "\(h) h")
        default: return String(localized: "\(h) h \(m) min")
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
            .overlay(alignment: .bottomLeading) {
                Text(DS.Format.bytes(item.bytes))
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textOnColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(DS.Palette.scrim))
                    .padding(6)
            }
            .overlay(alignment: .topTrailing) {
                if item.isVideo {
                    Text(DS.Format.duration(item.asset.duration))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textOnColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(DS.Palette.scrim))
                        .padding(6)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(DS.Palette.hairline, lineWidth: 1))
            .accessibilityElement()
            .accessibilityLabel("\(item.isVideo ? String(localized: "Video") : String(localized: "Photo")), \(DS.Format.bytes(item.bytes))")
    }
}
