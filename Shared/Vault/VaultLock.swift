import Foundation
import Observation

/// Is the vault set up, and is it open right now. One for the process.
///
/// Opening needs the code or Face ID; it closes the moment the app leaves the screen.
/// Adding to the vault never needs it open — like dropping a letter into a mailbox.
@MainActor
@Observable
final class VaultLock {
    static let shared = VaultLock()

    private(set) var isSetUp = VaultPasscode.isSet
    private(set) var isUnlocked = false
    var biometricsEnabled = VaultPasscode.biometricsEnabled {
        didSet { VaultPasscode.biometricsEnabled = biometricsEnabled }
    }
    let biometry = VaultPasscode.biometry

    /// Bumped on every lock — open screens drop what they decrypted.
    private(set) var lockCount = 0

    enum Attempt: Equatable {
        case unlocked
        /// Wrong code; `left` free tries before a pause.
        case wrong(left: Int)
        case paused(until: Date)
    }

    var canUseBiometrics: Bool { biometricsEnabled && biometry != .none }

    func setUp(code: String, biometrics: Bool) {
        // The key is made now, not on the first hide, so a failure shows up right here.
        _ = try? VaultCrypto.key()
        VaultPasscode.set(code)
        biometricsEnabled = biometrics
        isSetUp = true
        isUnlocked = true
    }

    func changeCode(to code: String) {
        VaultPasscode.set(code)
    }

    func unlock(code: String) -> Attempt {
        if let until = VaultPasscode.pausedUntil { return .paused(until: until) }
        guard VaultPasscode.matches(code) else {
            VaultPasscode.recordFailure()
            if let until = VaultPasscode.pausedUntil { return .paused(until: until) }
            return .wrong(left: max(0, VaultPasscode.freeAttempts - VaultPasscode.failures))
        }
        VaultPasscode.resetFailures()
        isUnlocked = true
        return .unlocked
    }

    func unlockWithBiometrics() async -> Bool {
        guard canUseBiometrics else { return false }
        guard await VaultPasscode.authenticateWithBiometrics(reason: "Откройте сейф") else { return false }
        VaultPasscode.resetFailures()
        isUnlocked = true
        return true
    }

    /// «Забыли код?»: the iPhone's own Face ID or passcode lets you set a new one.
    func verifyOwnerForReset() async -> Bool {
        await VaultPasscode.authenticateDeviceOwner(reason: "Подтвердите, что это вы, чтобы задать новый код сейфа")
    }

    func lock() {
        guard isUnlocked else { return }
        isUnlocked = false
        lockCount &+= 1
        VaultStore.clearScratch()
    }

    /// Another process (the share extension) may have set the vault up meanwhile.
    func refresh() {
        isSetUp = VaultPasscode.isSet
        biometricsEnabled = VaultPasscode.biometricsEnabled
    }
}
