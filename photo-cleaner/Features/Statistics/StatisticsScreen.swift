import SwiftUI

/// What the cleaning has added up to: the freed space and the next goal first,
/// then the achievements, then the numbers. Achievements live only here for now.
struct StatisticsScreen: View {
    /// Only a signal that something was freed; the figures come from `CleanupStats`.
    @AppStorage(CleanupProgress.key) private var freedBytes = 0
    @State private var stats = CleanupStats.read()
    /// Badges shown in color. New ones wait for their celebration.
    @State private var revealed = Achievement.celebratedCount()
    @State private var opened: Achievement?
    @State private var celebration: Celebration?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Celebration: Identifiable {
        let achievement: Achievement
        /// Others earned since the last visit.
        let others: Int
        var id: String { achievement.id }
    }

    private var unlockedCount: Int { Achievement.unlocked(at: stats.freed).count }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.xl) {
                FreedHeroCard(freed: stats.freed)
                    .dsAppear(index: 0)
                achievements
                    .dsAppear(index: 1)
                if stats.freed > 0 {
                    CleanupNumbersCard(stats: stats)
                        .dsAppear(index: 2)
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
            AchievementSheet(achievement: achievement, freed: stats.freed)
        }
        .fullScreenCover(item: $celebration, onDismiss: revealNew) { celebration in
            AchievementCelebration(achievement: celebration.achievement, others: celebration.others)
        }
        .onChange(of: freedBytes) { stats = CleanupStats.read() }
        .task(id: unlockedCount) { await celebrateNew() }
    }

    // MARK: Achievements

    private var achievements: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            HStack(alignment: .firstTextBaseline) {
                Text("Achievements")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(revealed) of \(Achievement.allCases.count)")
                    .dsFont(DS.Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.numericText())
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: DS.Spacing.s, alignment: .top), GridItem(.flexible(), alignment: .top)],
                spacing: DS.Spacing.xl
            ) {
                ForEach(Array(Achievement.allCases.enumerated()), id: \.element) { index, achievement in
                    cell(achievement, index: index)
                }
            }
        }
        .padding(DS.Spacing.l)
        .dsSurface()
    }

    private func cell(_ achievement: Achievement, index: Int) -> some View {
        let isUnlocked = index < revealed
        return Button {
            DSHaptics.shared.play(.tap)
            opened = achievement
        } label: {
            VStack(spacing: DS.Spacing.xs) {
                AchievementBadge(achievement: achievement, isUnlocked: isUnlocked)
                    .animation(DS.Motion.entrance.delay(reduceMotion ? 0 : Double(index) * DS.Motion.stagger), value: isUnlocked)
                VStack(spacing: 2) {
                    Text(achievement.title)
                        .dsFont(DS.Typography.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(isUnlocked ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                    Text(achievement.bytesText)
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(isUnlocked ? Text("Unlocked") : Text("Locked"))
    }

    // MARK: Celebration

    /// One celebration for everything earned since the last visit, for the highest of them.
    private func celebrateNew() async {
        let unlocked = Achievement.unlocked(at: stats.freed)
        guard unlocked.count > revealed, let top = unlocked.last else { return }
        // The screen settles first, so the grid is seen before it changes.
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        opened = nil
        Achievement.markCelebrated(unlocked.count)
        celebration = Celebration(achievement: top, others: unlocked.count - revealed - 1)
    }

    private func revealNew() {
        withAnimation(DS.Motion.standard) { revealed = max(revealed, Achievement.celebratedCount()) }
    }
}

// MARK: - Hero

/// The one loud element: everything freed so far and the way to the next badge.
private struct FreedHeroCard: View {
    let freed: Int64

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
        guard photos >= 10 else { return String(localized: "Clean up a little to earn your first achievement") }
        // An estimate reads better round: two leading digits are enough.
        var step = 1
        while photos / step >= 100 { step *= 10 }
        return String(localized: "Room for about \(photos / step * step) new photos")
    }

    @ViewBuilder
    private var goal: some View {
        if let next = Achievement.next(after: freed) {
            HStack(spacing: DS.Spacing.s) {
                AchievementBadge(achievement: next, isUnlocked: true, size: 52)
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            goalTitle(next)
                            Spacer(minLength: DS.Spacing.xs)
                            goalLeft(next)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            goalTitle(next)
                            goalLeft(next)
                        }
                    }
                    AchievementBar(
                        progress: shown / Double(next.bytes),
                        fill: .white,
                        track: .white.opacity(0.28)
                    )
                }
            }
            .padding(DS.Spacing.s)
            .background(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).fill(.black.opacity(0.16)))
            .accessibilityElement(children: .combine)
        } else {
            Text("All achievements earned. You're a legend!")
                .dsFont(DS.Typography.headline)
        }
    }

    private func goalTitle(_ next: Achievement) -> some View {
        Text(next.title)
            .dsFont(DS.Typography.callout)
            .fontWeight(.semibold)
            .lineLimit(1)
    }

    private func goalLeft(_ next: Achievement) -> some View {
        Text("\(DS.Format.bytes(next.bytes - freed)) to go")
            .dsFont(DS.Typography.caption)
            .monospacedDigit()
            .lineLimit(1)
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
