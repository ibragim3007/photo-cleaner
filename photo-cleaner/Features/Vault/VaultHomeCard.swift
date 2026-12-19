import SwiftUI

/// Wide flat indigo tile under the modes: the way into the vault. Says how much is inside,
/// never what — that needs the code.
///
/// A long press offers «Сменить код» and «Скрыть сейф» — the tile leaves the home screen
/// until it's switched back on in settings, with the code.
struct VaultHomeCard: View {
    @State private var library = VaultLibrary.shared
    @State private var lock = VaultLock.shared
    let action: () -> Void
    /// «Сменить код» — or «Придумать код» while there's none yet (then it's `action`).
    let onChangeCode: () -> Void
    let onHide: () -> Void
    /// A neutral card instead of solid indigo, while something else on Home has the spotlight.
    var isMuted = false

    private var ink: Color { isMuted ? DS.Palette.textPrimary : DS.Swatch.vault.onFill }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.m) {
                DSGlyphView(glyph: .lock, size: 30, weight: 0.12, color: isMuted ? DS.Swatch.vault.fill : ink)
                    .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Сейф")
                        .dsFont(DS.Typography.cardTitle)
                        .foregroundStyle(ink)
                    Text(subtitle)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(ink)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ink)
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(VaultGround(isMuted: isMuted))
            .animation(DS.Motion.standard, value: isMuted)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        // The lifted preview keeps the tile's own rounded corners.
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        .contextMenu { menu }
        .animation(.snappy, value: library.storedCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Сейф")
        .accessibilityValue(subtitle)
        .accessibilityHint("Личные фото и видео под кодом")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: lock.isSetUp ? "Сменить код" : "Придумать код") { changeCode() }
        .accessibilityAction(named: "Скрыть сейф") { hide() }
        .onAppear {
            library.refreshCount()
            lock.refresh()
        }
    }

    // MARK: Long-press menu

    @ViewBuilder
    private var menu: some View {
        Section {
            Button(action: changeCode) {
                Label(lock.isSetUp ? "Сменить код" : "Придумать код", systemImage: "key")
                Text(changeCodeDetail)
            }
        }
        Section {
            Button(action: hide) {
                Label("Скрыть сейф", systemImage: "eye.slash")
                Text("Вернуть — в настройках")
            }
        }
    }

    private var changeCodeDetail: String {
        guard lock.isSetUp else { return "4 цифры, чтобы открывать сейф" }
        return lock.canUseBiometrics ? "Нужен код или \(lock.biometry.title)" : "Нужен текущий код"
    }

    private func changeCode() {
        lock.isSetUp ? onChangeCode() : action()
    }

    private func hide() {
        onHide()
    }

    private var subtitle: String {
        let count = library.storedCount
        guard lock.isSetUp, count > 0 else { return "Личные фото под кодом\(lock.biometry == .faceID ? " и Face ID" : "")" }
        return "\(count) \(DS.Format.plural(count, "файл", "файла", "файлов")) под замком"
    }
}

/// Solid indigo, or a neutral card with a hairline when muted.
private struct VaultGround: ViewModifier {
    let isMuted: Bool

    func body(content: Content) -> some View {
        if isMuted {
            content
                .dsSurface(radius: DS.Radius.xl)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        } else {
            content.dsTile(.vault, radius: DS.Radius.xl)
        }
    }
}
