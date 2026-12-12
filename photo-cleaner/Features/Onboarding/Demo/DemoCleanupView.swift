import SwiftUI

struct DemoCleanup {
    struct Shot: Identifiable {
        let id: String
        let label: String
        let bytes: Int64
        var blur: CGFloat = 0
        var brightness: Double = 0
    }

    static let similar = [
        Shot(id: "pug-blur", label: "Смазано", bytes: 3_600_000),
        Shot(id: "pug", label: "Лучший кадр", bytes: 3_900_000),
        Shot(id: "pug-dark", label: "Темно", bytes: 3_800_000)
    ]
    static let junk = [
        Shot(id: "alley", label: "Темно", bytes: 3_400_000, brightness: -0.18),
        Shot(id: "waterfall", label: "Смазано", bytes: 4_700_000, blur: 6),
        Shot(id: "sea", label: "Засвечено", bytes: 2_500_000, brightness: 0.5)
    ]

    var mode = AppMode.similarPhotos
    var selected: Set<String> = Set(["pug-blur", "pug-dark"]).union(junk.map(\.id))
    var reviewed: Set<AppMode> = []

    var shots: [Shot] { mode == .similarPhotos ? Self.similar : Self.junk }
    var marked: [Shot] { shots.filter { selected.contains($0.id) } }
    var savings: Int64 { marked.reduce(0) { $0 + $1.bytes } }

    mutating func toggle(_ shot: Shot) {
        if !selected.insert(shot.id).inserted { selected.remove(shot.id) }
    }
}

struct DemoCleanupView: View {
    @Binding var cleanup: DemoCleanup

    private var reviewed: Bool { cleanup.reviewed.contains(cleanup.mode) }

    var body: some View {
        VStack(spacing: DS.Spacing.s) {
            DSSegmentedPicker(selection: $cleanup.mode, options: [.similarPhotos, .junkPhotos], swatch: cleanup.mode.swatch) { mode, _ in
                Text(mode == .similarPhotos ? "Похожие" : "Неудачные")
                    .dsFont(DS.Typography.button)
            }

            Spacer(minLength: 0)
            HStack(spacing: DS.Spacing.xs) {
                ForEach(cleanup.shots) { shot in
                    tile(shot)
                }
            }
            .disabled(reviewed)
            Spacer(minLength: 0)

            Text("\(reviewed ? "Экономия в демо" : "Можно освободить") · \(DS.Format.bytes(cleanup.savings))")
                .dsFont(DS.Typography.headline)
                .monospacedDigit()
                .contentTransition(.numericText())

            Button {
                withAnimation(DS.Motion.standard) {
                    if reviewed {
                        cleanup.reviewed.remove(cleanup.mode)
                    } else {
                        cleanup.reviewed.insert(cleanup.mode)
                    }
                }
            } label: {
                if reviewed {
                    Label("Вернуть снимки", systemImage: "arrow.uturn.backward")
                } else {
                    Label("Удалить \(cleanup.marked.count) фото", systemImage: "trash")
                }
            }
            .buttonStyle(.dsSecondary)
            .disabled(cleanup.marked.isEmpty)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.vertical, DS.Spacing.xs)
        .foregroundStyle(DS.Palette.textPrimary)
        .sensoryFeedback(.selection, trigger: cleanup.selected)
    }

    private func tile(_ shot: DemoCleanup.Shot) -> some View {
        let marked = cleanup.selected.contains(shot.id)
        let removed = marked && reviewed
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m)
        return Button {
            withAnimation(DS.Motion.standard) { cleanup.toggle(shot) }
        } label: {
            VStack(spacing: DS.Spacing.xs) {
                shape.fill(DS.Palette.surfaceMuted)
                    .aspectRatio(0.68, contentMode: .fit)
                    .overlay {
                        if removed {
                            Image(systemName: "trash")
                                .foregroundStyle(DS.Palette.textSecondary)
                        } else {
                            Image("story-\(shot.id)")
                                .resizable()
                                .scaledToFill()
                                .blur(radius: shot.blur, opaque: true)
                                .brightness(shot.brightness)
                        }
                    }
                    .clipShape(shape)
                    .overlay(alignment: .topTrailing) {
                        if !reviewed {
                            DSSelectionCheck(isOn: marked, swatch: .delete)
                                .padding(DS.Spacing.xs)
                        }
                    }
                    .overlay {
                        if marked && !reviewed { shape.strokeBorder(DS.Swatch.delete.gradient, lineWidth: 2) }
                    }
                Text(removed ? "Удалено" : shot.label)
                    .dsFont(DS.Typography.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(DS.Format.bytes(shot.bytes))
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.dsPressable)
        .accessibilityLabel("\(shot.label), \(DS.Format.bytes(shot.bytes))")
        .accessibilityValue(removed ? "Удалено" : marked ? "На удаление" : "Оставить")
        .accessibilityAddTraits(marked && !reviewed ? .isSelected : [])
    }
}
