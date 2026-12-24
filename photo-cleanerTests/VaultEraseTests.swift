import Foundation
import Testing
@testable import photo_cleaner

/// Deleting the account empties the vault, and a new vault works right after.
struct VaultEraseTests {
    @Test func wipingRemovesEverythingAndTheVaultStillTakesNewFiles() throws {
        let base = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = VaultStore(root: base.appending(path: "Vault", directoryHint: .isDirectory))
        let plain = base.appending(path: "photo.jpg")
        try Data("photo".utf8).write(to: plain)

        _ = try store.add(Self.draft(plain))
        store.saveAlbums([VaultAlbum(id: UUID(), title: "Trip", createdAt: .now)])
        #expect(store.loadItems().count == 1)
        #expect(store.loadAlbums().count == 1)

        store.wipe()
        #expect(store.loadItems().isEmpty)
        #expect(store.loadAlbums().isEmpty)

        _ = try store.add(Self.draft(plain))
        #expect(store.loadItems().count == 1)
    }

    private static func draft(_ url: URL) -> VaultDraft {
        VaultDraft(
            kind: .photo,
            files: [VaultDraftFile(role: .photo, url: url, uti: "public.jpeg", originalFilename: "IMG_1.JPG")],
            capturedAt: .now, pixelWidth: 10, pixelHeight: 10, duration: nil,
            latitude: nil, longitude: nil, isFavorite: false, thumbnail: Data("thumb".utf8)
        )
    }
}
