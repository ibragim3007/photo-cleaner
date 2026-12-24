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

    /// Off the home screen: no card, no «Спрятать» on photos. Settings bring it back — with the code.
    private(set) var isHidden = VaultShared.defaults.bool(forKey: VaultLock.hiddenKey)
    private static let hiddenKey = "vault.hidden"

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
        let attempt = verify(code: code)
        if attempt == .unlocked { isUnlocked = true }
        return attempt
    }

    /// Checks the code without opening the vault (changing it, bringing the vault back).
    /// Wrong guesses count toward the same pause as on the lock screen.
    func verify(code: String) -> Attempt {
        if let until = VaultPasscode.pausedUntil { return .paused(until: until) }
        guard VaultPasscode.matches(code) else {
            VaultPasscode.recordFailure()
            if let until = VaultPasscode.pausedUntil { return .paused(until: until) }
            return .wrong(left: max(0, VaultPasscode.freeAttempts - VaultPasscode.failures))
        }
        VaultPasscode.resetFailures()
        return .unlocked
    }

    func unlockWithBiometrics(reason: String = String(localized: "Open your vault")) async -> Bool {
        guard await verifyWithBiometrics(reason: reason) else { return false }
        isUnlocked = true
        return true
    }

    /// Face ID in place of the code, when it's turned on for the vault.
    func verifyWithBiometrics(reason: String) async -> Bool {
        guard canUseBiometrics, VaultPasscode.pausedUntil == nil else { return false }
        guard await VaultPasscode.authenticateWithBiometrics(reason: reason) else { return false }
        VaultPasscode.resetFailures()
        return true
    }

    // MARK: Hidden

    func hide() { setHidden(true) }

    /// Call only after the code (or Face ID) — or when there's no code to ask for.
    func reveal() { setHidden(false) }

    private func setHidden(_ hidden: Bool) {
        isHidden = hidden
        VaultShared.defaults.set(hidden, forKey: Self.hiddenKey)
    }

    /// «Забыли код?»: the iPhone's own Face ID or passcode lets you set a new one.
    func verifyOwnerForReset() async -> Bool {
        await verifyOwner(reason: String(localized: "Confirm it's you to set a new vault passcode"))
    }

    /// The iPhone's own Face ID or passcode.
    func verifyOwner(reason: String) async -> Bool {
        await VaultPasscode.authenticateDeviceOwner(reason: reason)
    }

    func lock() {
        guard isUnlocked else { return }
        isUnlocked = false
        lockCount &+= 1
        VaultStore.clearScratch()
    }

    /// Back to «not set up»: no code, no Face ID, on the home screen again.
    /// Only together with erasing what's inside.
    func reset() {
        lock()
        VaultPasscode.clear()
        biometricsEnabled = false
        isSetUp = false
        setHidden(false)
    }

    /// Another process (the share extension) may have set the vault up meanwhile.
    func refresh() {
        isSetUp = VaultPasscode.isSet
        biometricsEnabled = VaultPasscode.biometricsEnabled
        isHidden = VaultShared.defaults.bool(forKey: Self.hiddenKey)
    }
}
