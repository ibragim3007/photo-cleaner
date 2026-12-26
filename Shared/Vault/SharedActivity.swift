import Foundation

/// What the app and the share extension both do and achievements count. It lives in the
/// App Group, since the extension can't reach the app's own defaults.
nonisolated enum SharedActivity {
    private static let hiddenKey = "activity.hiddenInVault"
    private static let compressedKey = "activity.compressedFromPhotos"

    /// Photos and videos ever put into the vault. Taking them out doesn't lower it.
    static func hiddenInVault(in defaults: UserDefaults = VaultShared.defaults) -> Int {
        defaults.integer(forKey: hiddenKey)
    }

    static func recordHidden(_ count: Int, in defaults: UserDefaults = VaultShared.defaults) {
        defaults.set(hiddenInVault(in: defaults) + count, forKey: hiddenKey)
    }

    /// Files made lighter from the share sheet in Photos.
    static func compressedFromPhotos(in defaults: UserDefaults = VaultShared.defaults) -> Int {
        defaults.integer(forKey: compressedKey)
    }

    static func recordCompressedFromPhotos(_ count: Int, in defaults: UserDefaults = VaultShared.defaults) {
        defaults.set(compressedFromPhotos(in: defaults) + count, forKey: compressedKey)
    }

    /// «Удалить аккаунт».
    static func reset(in defaults: UserDefaults = VaultShared.defaults) {
        defaults.removeObject(forKey: hiddenKey)
        defaults.removeObject(forKey: compressedKey)
    }
}
