import SwiftUI

/// Wide midnight tile under the modes: the way into the vault. Says how much is inside,
/// never what — that needs the code.
struct VaultHomeCard: View {
    @State private var library = VaultLibrary.shared
    @State private var lock = VaultLock.shared
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.m) {
                DSGlyphView(glyph: .lock, size: 30, weight: 0.12, color: .white)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(.white.opacity(0.16)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Сейф")
                        .dsFont(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.textOnColor)
                    Text(subtitle)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(DS.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsGlossy(.vault, radius: DS.Radius.xl)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .animation(.snappy, value: library.storedCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Сейф")
        .accessibilityValue(subtitle)
        .accessibilityHint("Личные фото и видео под кодом")
        .accessibilityAddTraits(.isButton)
        .onAppear {
            library.refreshCount()
            lock.refresh()
        }
    }

    private var subtitle: String {
        let count = library.storedCount
        guard lock.isSetUp, count > 0 else { return "Личные фото под кодом\(lock.biometry == .faceID ? " и Face ID" : "")" }
        return "\(count) \(DS.Format.plural(count, "файл", "файла", "файлов")) под замком"
    }
}
