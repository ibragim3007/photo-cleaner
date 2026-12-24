import CommonCrypto
import Foundation
import LocalAuthentication

/// The vault's 4-digit code: stored only as a salted PBKDF2 hash in the keychain,
/// with a growing pause after wrong guesses.
nonisolated enum VaultPasscode {
    static let length = 4

    private static let account = "vault.passcode"
    private static let iterations: UInt32 = 120_000
    private static let failuresKey = "vault.failures"
    private static let pausedUntilKey = "vault.pausedUntil"
    private static let biometricsKey = "vault.biometrics"

    static var isSet: Bool { VaultKeychain.read(account) != nil }

    static func set(_ code: String) {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        VaultKeychain.write(salt + hash(code, salt: salt), for: account)
        resetFailures()
    }

    static func clear() {
        VaultKeychain.delete(account)
        resetFailures()
    }

    static func matches(_ code: String) -> Bool {
        guard let stored = VaultKeychain.read(account), stored.count > 16 else { return false }
        let salt = stored.prefix(16)
        let expected = stored.dropFirst(16)
        let actual = hash(code, salt: Data(salt))
        // Constant-time compare.
        guard actual.count == expected.count else { return false }
        return zip(actual, expected).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func hash(_ code: String, salt: Data) -> Data {
        var derived = Data(count: 32)
        let password = Array(code.utf8).map { Int8(bitPattern: $0) }
        derived.withUnsafeMutableBytes { output in
            salt.withUnsafeBytes { saltBytes in
                _ = CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    password, password.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    iterations,
                    output.bindMemory(to: UInt8.self).baseAddress, 32
                )
            }
        }
        return derived
    }

    // MARK: Wrong guesses

    /// Free tries before the first pause.
    static let freeAttempts = 5

    static var failures: Int { VaultShared.defaults.integer(forKey: failuresKey) }

    /// Set after too many wrong codes; nothing is accepted until then.
    static var pausedUntil: Date? {
        let value = VaultShared.defaults.double(forKey: pausedUntilKey)
        guard value > 0 else { return nil }
        let date = Date(timeIntervalSince1970: value)
        return date > .now ? date : nil
    }

    /// Counts a wrong code. From the fifth one on, each adds a longer pause: 30 s, 1 min, 5 min, 15 min…
    static func recordFailure() {
        let count = failures + 1
        VaultShared.defaults.set(count, forKey: failuresKey)
        guard count >= freeAttempts else { return }
        let steps: [TimeInterval] = [30, 60, 300, 900, 3600]
        let pause = steps[min(count - freeAttempts, steps.count - 1)]
        VaultShared.defaults.set(Date.now.addingTimeInterval(pause).timeIntervalSince1970, forKey: pausedUntilKey)
    }

    static func resetFailures() {
        VaultShared.defaults.removeObject(forKey: failuresKey)
        VaultShared.defaults.removeObject(forKey: pausedUntilKey)
    }

    // MARK: Biometrics

    static var biometricsEnabled: Bool {
        get { VaultShared.defaults.bool(forKey: biometricsKey) }
        set { VaultShared.defaults.set(newValue, forKey: biometricsKey) }
    }

    enum Biometry: Equatable {
        case faceID, touchID, opticID, none

        var title: String {
            switch self {
            case .faceID: "Face ID"
            case .touchID: "Touch ID"
            case .opticID: "Optic ID"
            case .none: ""
            }
        }

        var symbol: String {
            switch self {
            case .faceID: "faceid"
            case .touchID: "touchid"
            case .opticID: "opticid"
            case .none: "lock"
            }
        }
    }

    /// What this device offers, if it's set up.
    static var biometry: Biometry {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .none }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .none
        }
    }

    /// Face ID / Touch ID prompt. True when it was the owner.
    static func authenticateWithBiometrics(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = String(localized: "Enter Passcode")
        return (try? await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)) ?? false
    }

    /// Face ID or the iPhone's own passcode — the way back in after a forgotten vault code.
    static func authenticateDeviceOwner(reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
