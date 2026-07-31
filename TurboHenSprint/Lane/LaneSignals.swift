import Foundation
import UIKit
import UserNotifications
import FirebaseMessaging

/// Push subsystem: APNs registration, FCM token, permission flow (per the
/// opt-in contract — see `LanePermitView`), and tap extraction. Cold-start
/// taps are delivered here too: `UNUserNotificationCenter.current().delegate`
/// is set synchronously in `AppDelegate.didFinishLaunching`, before it
/// returns, so iOS calls `didReceive(response:)` shortly after a killed-app
/// launch via notification tap — no separate SceneDelegate bridge needed.
final class LaneSignals: NSObject {
    static let shared = LaneSignals()

    private(set) var fcmToken: String?
    /// Fired when a fresh FCM token arrives — the router re-POSTs the
    /// config body immediately per the contract (never send an empty token).
    var onTokenRefresh: (() -> Void)?
    /// Fired when a push is tapped while the router already has a live
    /// screen on-screen (as opposed to a cold-start tap consumed at boot).
    var onPushDestination: ((String) -> Void)?

    private static let cooldownKey = "ths.lane.pushCooldownUntil"

    private override init() { super.init() }

    func bootstrapAtLaunch() {
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        UIApplication.shared.registerForRemoteNotifications()
    }

    func setApnsToken(_ token: Data) {
        Messaging.messaging().apnsToken = token
    }

    // MARK: Permission flow (LanePermitView contract)

    private var inCooldown: Bool {
        let until = UserDefaults.standard.double(forKey: Self.cooldownKey)
        return until > 0 && Date().timeIntervalSince1970 < until
    }

    /// `LanePermitView` is shown once before the first browser entry, then
    /// again after a "Skip" cooldown lapses — never once the OS has an
    /// authorized/denied answer on record, since asking again would be a
    /// no-op system dialog that just interrupts the flow.
    func shouldOfferPermitScreen() async -> Bool {
        let status = await currentAuthorizationStatus()
        guard status == .notDetermined else { return false }
        return !inCooldown
    }

    func recordSkipCooldown() {
        let until = Date().timeIntervalSince1970 + LaneSettings.pushSnoozeSeconds
        UserDefaults.standard.set(until, forKey: Self.cooldownKey)
    }

    private func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: APNs → FCM token delay
    // `Messaging.token()` returns nil until APNs registers, which trails
    // permission grant by longer than the pre-permission delay.

    func awaitPushToken(extendedWait: Bool) async -> String? {
        let attempts = extendedWait ? 16 : LaneSettings.pushTokenPollCount
        let stepMs = extendedWait ? 760 : LaneSettings.pushTokenPollStepMs
        for _ in 0..<attempts {
            if let token = try? await Messaging.messaging().token(), !token.isEmpty {
                fcmToken = token
                return token
            }
            try? await Task.sleep(nanoseconds: UInt64(stepMs) * 1_000_000)
        }
        return fcmToken
    }

    // MARK: Payload → destination URL

    /// Well-known FCM/APNs bookkeeping keys — excluded from the fallback
    /// scan below so it can't mistake them for a destination.
    private static let nonDestinationKeys: Set<String> = [
        "aps", "gcm.message_id", "gcm.notification.e", "google.c.a.e",
        "google.c.a.c_id", "google.c.a.ts", "google.c.fid", "google.c.sender.id",
        "content-available", "mutable-content", "fcm_options", "title", "body",
    ]

    static func extractDestination(from userInfo: [AnyHashable: Any]) -> String? {
        let candidateKeys = ["url", "link", "target", "deeplink", "deep_link"]
        func search(_ dict: [AnyHashable: Any]) -> String? {
            for key in candidateKeys {
                if let value = dict[key] as? String, !value.isEmpty { return value }
            }
            for nestedKey in ["data", "payload"] {
                if let nested = dict[nestedKey] as? [AnyHashable: Any], let found = search(nested) {
                    return found
                }
            }
            return nil
        }
        if let raw = search(userInfo) { return normalizeScheme(raw) }

        // Fallback: the backend may use a key name outside the known set.
        // Scan every remaining top-level string value and take the first
        // one that actually parses as a usable URL once normalized — this
        // can't do harm even if it guesses wrong, since `LaneAllowlist`
        // still gates whatever comes out of this before it's ever used.
        for (key, value) in userInfo {
            guard let keyString = key as? String, !nonDestinationKeys.contains(keyString.lowercased()),
                  let stringValue = value as? String, !stringValue.isEmpty else { continue }
            let candidate = normalizeScheme(stringValue)
            if let host = URL(string: candidate)?.host, host.contains(".") { return candidate }
        }
        return nil
    }

    /// Some backends send a bare host/path with no scheme (e.g.
    /// `"team-s.club/promo"`) — `URL(string:)` then parses that as a
    /// relative path with no `host` at all, which fails `LaneAllowlist`
    /// silently (looks exactly like "the push link does nothing"). Assume
    /// https when no scheme is present, same as every other URL in this app.
    private static func normalizeScheme(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return raw }
        return "https://" + raw
    }
}

extension LaneSignals: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken token: String?) {
        fcmToken = token
        guard token != nil else { return }
        onTokenRefresh?()
    }
}

extension LaneSignals: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // System presents the banner directly — no duplicate local notification.
        completionHandler([.banner, .badge, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let extracted = Self.extractDestination(from: userInfo)
        #if DEBUG
        NSLog("[lane.signals] didReceive tap, userInfo: %@ extracted: %@ allowed: %@",
              "\(userInfo)", extracted ?? "nil",
              extracted.map { LaneAllowlist.isAllowed($0) ? "yes" : "no" } ?? "n/a")
        #endif
        if let destination = extracted, LaneAllowlist.isAllowed(destination) {
            LaneStore.setPendingPushDestination(destination)
            onPushDestination?(destination)
        }
        completionHandler()
    }
}
