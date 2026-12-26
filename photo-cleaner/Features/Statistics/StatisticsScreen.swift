import SwiftUI

/// What the cleaning has added up to: the freed space and the next goal first, then the
/// achievements by section or the numbers. Outside of it only the card in Settings shows achievements.
struct StatisticsScreen: View {
    private enum Tab: CaseIterable { case achievements, numbers }

    /// Only a signal that something was freed; the figures come from `CleanupStats`.
    @AppStorage(CleanupProgress.key) private var freedBytes = 0
    @State private var stats = CleanupStats.read()
    @State private var progress = AchievementProgress.read()
    @State private var tab = Tab.achievements
    /// What has had its celebration: a new badge gets its color only after it.
    @State private var revealed = Achievement.celebrated()
    @State private var opened: Achievement?
    @State private var celebration: Celebration?
    @State private var vaultLock = VaultLock.shared

    private struct Celebration: Identifiable {
        let achievement: Achievement
        /// Others earned since the last visit.
        let others: Int
        var id: String { achievement.id }
    }

    private var sections: [AchievementSection] { AchievementSection.shown(isVaultHidden: vaultLock.isHidden) }

    /// Earned, celebrated or not.
    private var unlocked: Set<Achievement> {
        Set(sections.flatMap(\.achievements).filter(progress.isUnlocked))
    }

    var body: some View {
        // An undone swipe can take a celebrated one back.
        let unlocked = unlocked
        ScrollView {
            VStack(spacing: DS.Spacing.l) {
                FreedHeroCard(freed: stats.freed, progress: progress)
                    .dsAppear(index: 0)
                // Before the first cleanup there are no numbers to switch to.
                if stats.freed > 0 {
                    DSSegmentedPicker(selection: $tab, options: Tab.allCases) { tab, _ in
                        Text(tab == .achievements ? "Achievements" : "By the Numbers")
                            .dsFont(DS.Typography.button)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .dsAppear(index: 1)
                }
                switch tab {
                case .achievements:
                    ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                        AchievementSectionCard(section: section, progress: progress, revealed: revealed.intersection(unlocked)) { opened = $0 }
                            .dsAppear(index: index + 2)
                    }
                case .numbers:
                    CleanupNumbersCard(stats: stats)
                }
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.xs)
            .padding(.bottom, DS.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .dsScreenBackground()
        .navigationTitle("Statistics")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $opened) { achievement in
            AchievementSheet(achievement: achievement, progress: progress)
        }
        .fullScreenCover(item: $celebration, onDismiss: revealNew) { celebration in
            AchievementCelebration(achievement: celebration.achievement, others: celebration.others)
        }
        .onAppear(perform: refresh)
        .onChange(of: freedBytes, refresh)
        .task(id: unlocked) { await celebrateNew() }
    }

    private func refresh() {
        stats = CleanupStats.read()
        progress = AchievementProgress.read()
    }

    // MARK: Celebration

    /// One celebration for everything earned since the last visit, for the highest step of them.
    private func celebrateNew() async {
        let new = Achievement.allCases.filter { unlocked.contains($0) && !revealed.contains($0) }
        func step(_ achievement: Achievement) -> Int {
            Achievement.all(in: achievement.track).firstIndex(of: achievement) ?? 0
        }
        guard let top = new.max(by: { step($0) < step($1) }) else { return }
        // The screen settles first, so the badges are seen before they change.
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        opened = nil
        tab = .achievements
        Achievement.markCelebrated(revealed.union(new))
        celebration = Celebration(achievement: top, others: new.count - 1)
    }

    private func revealNew() {
        withAnimation(DS.Motion.standard) { revealed = Achievement.celebrated() }
    }
}

// MARK: - Hero

/// The one loud element: everything freed so far and the way to the next badge.
private struct FreedHeroCard: View {
    let freed: Int64
    let progress: AchievementProgress

    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// An ordinary iPhone photo.
    private static let photoBytes: Int64 = 2_500_000

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("Space freed")
                    .dsFont(DS.Typography.headline)
                CountingBytes(bytes: shown)
                    .font(.system(size: 60, weight: .heavy, design: .rounded))
                    .tracking(-1.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(caption)
                    .dsFont(DS.Typography.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(DS.Format.bytes(freed)) freed"))
            .accessibilityValue(caption)

            goal
        }
        .foregroundStyle(DS.Swatch.recommendation.onFill)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.l)
        .dsTile(.recommendation)
        .onAppear { count(to: freed) }
        .onChange(of: freed) { count(to: freed) }
    }

    private func count(to bytes: Int64) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { shown = Double(bytes) }
    }

    private var caption: String {
        let photos = Int(freed / Self.photoBytes)
        guard photos >= 10 else { return String(localized: "Clean up a little, and this figure will grow") }
        // An estimate reads better round: two leading digits are enough.
        var step = 1
        while photos / step >= 100 { step *= 10 }
        return String(localized: "Room for about \(photos / step * step) new photos")
    }

    @ViewBuilder
    private var goal: some View {
        if let next = progress.next(in: .space) {
            AchievementGoal(
                achievement: next, progress: progress, shown: shown / Double(next.goal),
                fill: .white, track: .white.opacity(0.28)
            )
                .padding(DS.Spacing.s)
                .background(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).fill(.black.opacity(0.16)))
        }
    }
}

/// A size that runs through the values in between while it animates.
private struct CountingBytes: View, Animatable {
    var bytes: Double

    var animatableData: Double {
        get { bytes }
        set { bytes = newValue }
    }

    var body: some View {
        Text(DS.Format.bytes(Int64(bytes))).monospacedDigit()
    }
}

/// Flat capsule progress toward an achievement.
struct AchievementBar: View {
    let progress: Double
    var fill: Color = DS.Palette.accent
    var track: Color = DS.Palette.surfaceMuted

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(fill)
                    .frame(width: progress > 0 ? max(8, geo.size.width * min(1, progress)) : 0)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Numbers

/// How the space was freed: the tally and the months.
private struct CleanupNumbersCard: View {
    let stats: CleanupStats

    @State private var isGrown = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            if !cells.isEmpty {
                header("By the Numbers")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.s), GridItem(.flexible())], spacing: DS.Spacing.s) {
                    ForEach(cells, id: \.title) { cell($0) }
                }
            }
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                header("By Month")
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    monthRow(row, index: index)
                }
            }
        }
        .padding(DS.Spacing.l)
        .dsSurface()
        .onAppear {
            withAnimation(DS.Motion.entrance.delay(0.25)) { isGrown = true }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .dsFont(DS.Typography.headline)
            .foregroundStyle(DS.Palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Cells

    private struct Cell {
        let value: String
        let title: String
        let swatch: DS.Swatch
    }

    /// Only what has happened: a zero is no reward.
    private var cells: [Cell] {
        var cells: [Cell] = []
        func number(_ value: Int) -> String { value.formatted(.number.locale(DS.Format.locale)) }
        if stats.deletedFiles > 0 {
            cells.append(Cell(value: number(stats.deletedFiles), title: String(localized: "Files deleted"), swatch: .sunset))
        }
        if stats.cleanups > 0 {
            cells.append(Cell(value: number(stats.cleanups), title: String(localized: "Cleanups"), swatch: .ocean))
        }
        if stats.biggest > 0 {
            cells.append(Cell(value: DS.Format.bytes(stats.biggest), title: String(localized: "Biggest cleanup"), swatch: .gold))
        }
        if stats.compressionSaved > 0 {
            cells.append(Cell(value: DS.Format.bytes(stats.compressionSaved), title: String(localized: "Saved by compressing"), swatch: .lagoon))
        }
        return cells
    }

    private func cell(_ cell: Cell) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(cell.value)
                .dsFont(DS.Typography.cardTitle)
                .monospacedDigit()
                .foregroundStyle(cell.swatch.ink)
            Text(cell.title)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.s)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(DS.Palette.surfaceMuted)
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: Months

    private struct Row {
        let title: String
        let bytes: Int64
    }

    /// The six latest months; the rest of the total, dated or not, is folded into «Раньше».
    private var rows: [Row] {
        let thisYear = Calendar(identifier: .gregorian).component(.year, from: .now)
        let recent = stats.months.prefix(6)
        var rows = recent.map { month in
            let name = DS.Format.monthName(month.month)
            return Row(title: month.year == thisYear ? name : "\(name) \(month.year)", bytes: month.bytes)
        }
        let earlier = stats.freed - recent.reduce(0) { $0 + $1.bytes }
        if earlier > 0 { rows.append(Row(title: String(localized: "Earlier"), bytes: earlier)) }
        return rows
    }

    private func monthRow(_ row: Row, index: Int) -> some View {
        let most = Double(max(1, rows.map(\.bytes).max() ?? 1))
        return HStack(spacing: DS.Spacing.s) {
            Text(row.title)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 84, alignment: .leading)
            AchievementBar(progress: isGrown ? Double(row.bytes) / most : 0.001)
                .animation(DS.Motion.entrance.delay(Double(index) * DS.Motion.stagger), value: isGrown)
            Text(DS.Format.bytes(row.bytes))
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 64, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Statistics") {
    NavigationStack { StatisticsScreen() }
}
