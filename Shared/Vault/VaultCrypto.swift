import CryptoKit
import Foundation
import Security

/// Where the app and its share extension meet: one App Group for files, defaults and keychain.
nonisolated enum VaultShared {
    static let appGroup = "group.ibragim.photo-cleaner"

    /// Settings both the app and the extension read.
    static let defaults = UserDefaults(suiteName: appGroup) ?? .standard

    /// The shared container; the app's own Application Support if the group isn't available.
    static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return url
        }
        return URL.applicationSupportDirectory
    }
}

// MARK: - Keychain

/// Tiny keychain wrapper. Items live in the App Group's access group so the share
/// extension sees them too; where that group isn't signed in (some simulator builds),
/// it falls back to the app's own keychain.
nonisolated enum VaultKeychain {
    private static let service = "ibragim.photo-cleaner.vault"

    static func read(_ account: String) -> Data? {
        for group in groups {
            var query = baseQuery(account, group: group)
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            var result: AnyObject?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess {
                return result as? Data
            }
        }
        return nil
    }

    @discardableResult
    static func write(_ data: Data, for account: String) -> Bool {
        delete(account)
        for group in groups {
            var query = baseQuery(account, group: group)
            query[kSecValueData] = data
            // Readable after the first unlock since boot: the share extension can add to
            // the vault without the app being open. Never leaves this device (no backups).
            query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let status = SecItemAdd(query as CFDictionary, nil)
            if status == errSecSuccess { return true }
            // Only a missing entitlement is worth retrying without the group.
            guard status == errSecMissingEntitlement else { return false }
        }
        return false
    }

    static func delete(_ account: String) {
        for group in groups {
            SecItemDelete(baseQuery(account, group: group) as CFDictionary)
        }
    }

    private static var groups: [String?] { [VaultShared.appGroup, nil] }

    private static func baseQuery(_ account: String, group: String?) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecUseDataProtectionKeychain: true,
        ]
        if let group { query[kSecAttrAccessGroup] = group }
        return query
    }
}

// MARK: - Crypto

/// AES-GCM with a random 256-bit key that never leaves the keychain.
///
/// Files are sealed in 1 MB chunks, so a 2 GB video never has to fit in memory
/// (the share extension has ~120 MB). Every chunk carries its index and a "last"
/// flag as authenticated data: chunks can't be reordered, swapped or cut off.
nonisolated enum VaultCrypto {
    enum Failure: Error { case noKey, corrupt }

    private static let keyAccount = "vault.key"
    private static let magic = Data("PCV1".utf8)
    private static let chunkSize = 1 << 20

    /// The vault key, created on first use.
    static func key() throws -> SymmetricKey {
        if let data = VaultKeychain.read(keyAccount), data.count == 32 {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        guard VaultKeychain.write(data, for: keyAccount) else { throw Failure.noKey }
        return key
    }

    static var hasKey: Bool { VaultKeychain.read(keyAccount)?.count == 32 }

    /// Whatever was sealed with the key can't be opened after this.
    static func deleteKey() { VaultKeychain.delete(keyAccount) }

    // MARK: Data

    static func seal(_ data: Data) throws -> Data {
        let key = try key()
        var output = magic
        var offset = 0
        var index: UInt64 = 0
        repeat {
            let end = min(offset + chunkSize, data.count)
            let chunk = data.subdata(in: offset..<end)
            output.append(try sealChunk(chunk, index: index, isLast: end == data.count, key: key))
            offset = end
            index += 1
        } while offset < data.count
        return output
    }

    static func open(_ sealed: Data) throws -> Data {
        let key = try key()
        guard sealed.prefix(magic.count) == magic else { throw Failure.corrupt }
        var output = Data()
        var offset = magic.count
        var index: UInt64 = 0
        var sawLast = false
        while offset < sealed.count {
            guard !sawLast, offset + 5 <= sealed.count else { throw Failure.corrupt }
            let isLast = sealed[offset] == 1
            let length = Int(readUInt32(sealed, at: offset + 1))
            let start = offset + 5
            guard length > 0, start + length <= sealed.count else { throw Failure.corrupt }
            let box = try AES.GCM.SealedBox(combined: sealed.subdata(in: start..<start + length))
            output.append(try AES.GCM.open(box, using: key, authenticating: aad(index, isLast: isLast)))
            offset = start + length
            index += 1
            sawLast = isLast
        }
        guard sawLast else { throw Failure.corrupt }
        return output
    }

    // MARK: Files

    /// Encrypts `source` into `destination`, chunk by chunk.
    static func sealFile(at source: URL, to destination: URL) throws {
        let key = try key()
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let input = try FileHandle(forReadingFrom: source)
        let output = try FileHandle(forWritingTo: destination)
        defer {
            try? input.close()
            try? output.close()
        }
        try output.write(contentsOf: magic)

        var index: UInt64 = 0
        var chunk = try input.read(upToCount: chunkSize) ?? Data()
        repeat {
            try autoreleasepool {
                let next = try input.read(upToCount: chunkSize) ?? Data()
                let isLast = next.isEmpty
                try output.write(contentsOf: sealChunk(chunk, index: index, isLast: isLast, key: key))
                chunk = next
                index += 1
            }
        } while !chunk.isEmpty
    }

    /// Decrypts `source` into a plain file at `destination`.
    static func openFile(at source: URL, to destination: URL) throws {
        let key = try key()
        FileManager.default.createFile(
            atPath: destination.path,
            contents: nil,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        let input = try FileHandle(forReadingFrom: source)
        let output = try FileHandle(forWritingTo: destination)
        defer {
            try? input.close()
            try? output.close()
        }
        guard try input.read(upToCount: magic.count) == magic else { throw Failure.corrupt }

        var index: UInt64 = 0
        var sawLast = false
        while let header = try input.read(upToCount: 5), !header.isEmpty {
            guard !sawLast, header.count == 5 else { throw Failure.corrupt }
            let isLast = header[header.startIndex] == 1
            let length = Int(readUInt32(header, at: 1))
            guard let body = try input.read(upToCount: length), body.count == length else { throw Failure.corrupt }
            try autoreleasepool {
                let box = try AES.GCM.SealedBox(combined: body)
                try output.write(contentsOf: AES.GCM.open(box, using: key, authenticating: aad(index, isLast: isLast)))
            }
            index += 1
            sawLast = isLast
        }
        guard sawLast else { throw Failure.corrupt }
    }

    // MARK: Chunks

    /// `[last flag: 1 byte][length: 4 bytes][nonce + ciphertext + tag]`.
    private static func sealChunk(_ chunk: Data, index: UInt64, isLast: Bool, key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.seal(chunk, using: key, authenticating: aad(index, isLast: isLast))
        guard let combined = box.combined else { throw Failure.corrupt }
        var output = Data([isLast ? 1 : 0])
        var length = UInt32(combined.count).bigEndian
        output.append(Data(bytes: &length, count: 4))
        output.append(combined)
        return output
    }

    private static func aad(_ index: UInt64, isLast: Bool) -> Data {
        var value = index.bigEndian
        var data = Data(bytes: &value, count: 8)
        data.append(isLast ? 1 : 0)
        return data
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        let start = data.startIndex + offset
        return data[start..<start + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }
}
