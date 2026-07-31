import Foundation
import Security

/// Persistence for the lane's routing state: `UserDefaults` for flags/mode
/// (non-sensitive), Keychain for the saved destination URL. Key prefix is
/// project-specific — do not copy `era.hatch.*` from the template.
enum LaneStore {
    private static let defaults = UserDefaults.standard
    private static let prefix = "ths.lane."
    private static let keychainService = "com.turbohensprint.turbohensprintgame.lane"

    // MARK: Mode

    static var route: LaneRoute {
        get { LaneRoute(rawValue: defaults.string(forKey: prefix + "route") ?? "") ?? .fresh }
        set { defaults.set(newValue.rawValue, forKey: prefix + "route") }
    }

    // MARK: Saved destination (Keychain) + expiry (UserDefaults)

    static func saveDestination(_ url: String, expires: TimeInterval?) {
        keychainSet(url, key: "savedUrl")
        let expiry = expires ?? (Date().timeIntervalSince1970 + Double(LaneSettings.savedUrlExpiryDays) * 86_400)
        defaults.set(expiry, forKey: prefix + "savedUrlExpiry")
    }

    /// Returns the saved destination only if it hasn't expired.
    static func validSavedDestination() -> String? {
        guard let url = keychainGet(key: "savedUrl"), !url.isEmpty else { return nil }
        let expiry = defaults.double(forKey: prefix + "savedUrlExpiry")
        guard expiry > 0, Date().timeIntervalSince1970 < expiry else { return nil }
        return url
    }

    /// Returns the saved destination even if its normal expiry has passed —
    /// the last-resort fallback for a returning web user when a fresh config
    /// POST fails outright. Mirrors `_returningPortal`'s use of `cached` in
    /// the Flutter template: an expired URL is still a better outcome than
    /// the "NO INTERNET CONNECTION" screen when the device is genuinely
    /// online but the backend (or the request itself) just failed.
    static func savedDestinationIgnoringExpiry() -> String? {
        let url = keychainGet(key: "savedUrl")
        return (url?.isEmpty ?? true) ? nil : url
    }

    static func clearSavedDestination() {
        keychainDelete(key: "savedUrl")
        defaults.removeObject(forKey: prefix + "savedUrlExpiry")
    }

    // MARK: One-shot push destination (cold-start or foreground tap)

    static func setPendingPushDestination(_ url: String) {
        defaults.set(url, forKey: prefix + "pendingPush")
    }

    /// Consumes (reads + clears) the pending push URL. One-shot by design —
    /// a second read returns nil. Forces an immediate disk sync: this value
    /// carries attacker-reachable content (a push payload), so it must not
    /// survive an abrupt process kill between the read and the next launch.
    static func consumePendingPushDestination() -> String? {
        guard let url = defaults.string(forKey: prefix + "pendingPush"), !url.isEmpty else { return nil }
        defaults.removeObject(forKey: prefix + "pendingPush")
        defaults.synchronize()
        return url
    }

    // MARK: Push token snooze (re-fetch cooldown after a failed config POST)

    static var nextAllowedRetry: Date {
        get { Date(timeIntervalSince1970: defaults.double(forKey: prefix + "retryNotBefore")) }
        set { defaults.set(newValue.timeIntervalSince1970, forKey: prefix + "retryNotBefore") }
    }

    // MARK: ATT

    static var attPrompted: Bool {
        get { defaults.bool(forKey: prefix + "attPrompted") }
        set { defaults.set(newValue, forKey: prefix + "attPrompted") }
    }

    // MARK: Keychain

    private static func keychainSet(_ value: String, key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func keychainGet(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func keychainDelete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
