import SwiftUI

/// Wide neutral tile under the modes: the way into the vault. Says how much is inside,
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

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.m) {
                DSGlyphView(glyph: .lock, size: 30, weight: 0.12, color: DS.Swatch.vault.fill)
                    .frame(width: DS.Size.iconBadge, height: DS.Size.iconBadge)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Vault")
                        .dsFont(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(DS.Palette.textPrimary)
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsSurface(radius: DS.Radius.xl)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        // The lifted preview keeps the tile's own rounded corners.
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        .contextMenu { menu }
        .animation(.snappy, value: library.storedCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Vault")
        .accessibilityValue(subtitle)
        .accessibilityHint("Private photos and videos behind a passcode")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: lock.isSetUp ? Text("Change Passcode") : Text("Create a Passcode")) { changeCode() }
        .accessibilityAction(named: "Hide Vault") { hide() }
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
                Label(lock.isSetUp ? "Change Passcode" : "Create a Passcode", systemImage: "key")
                Text(changeCodeDetail)
            }
        }
        Section {
            Button(action: hide) {
                Label("Hide Vault", systemImage: "eye.slash")
                Text("You can bring it back in Settings")
            }
        }
    }

    private var changeCodeDetail: String {
        guard lock.isSetUp else { return String(localized: "4 digits to open your vault") }
        return lock.canUseBiometrics ? String(localized: "Requires your passcode or \(lock.biometry.title)") : String(localized: "Requires your current passcode")
    }

    private func changeCode() {
        lock.isSetUp ? onChangeCode() : action()
    }

    private func hide() {
        onHide()
    }

    private var subtitle: String {
        let count = library.storedCount
        guard lock.isSetUp, count > 0 else {
            return lock.biometry == .faceID
                ? String(localized: "Private photos behind a passcode and Face ID")
                : String(localized: "Private photos behind a passcode")
        }
        return String(localized: "\(count) files under lock")
    }
}
