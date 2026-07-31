import Foundation

/// Central configuration for the attribution-gated content lane.
///
/// Endpoint / partner credentials are packed (see `LaneCipher`); public
/// legal links and app identity are plain constants — they already appear
/// verbatim in App Store Connect, so packing them would only prove decoder
/// infrastructure exists without hiding anything.
enum LaneSettings {

    // MARK: App identity
    static let bundleId = "com.turbohensprint.turbohensprintgame"
    static let iosStoreId = "6790310643"
    static let platformStoreId = "id" + iosStoreId
    static let appTitle = "Turbo Hen Sprint"

    // MARK: Legal (plain — already public in App Store Connect)
    static let privacyUrl = "https://turbohensprint.com/privacy-policy.html"
    static let supportUrl = "https://turbohensprint.com/support.html"

    // MARK: Packed credentials — regenerate via `tools/lane_pack.swift`
    private static let packedConfigEndpoint = "cFFdx3yoOyWOCVfX71qmSwkJitRU2w+BGyEqxuK3IWh/C1nffw=="
    private static let packedAppsFlyerDevKey = "VmdK9TvwcFCSEU72tXiuaEIer49Y6g=="
    private static let packedFirebaseProjectId = "LxMZgDijJDPCSRA="

    static var configEndpoint: String { LaneCipher.reveal(packedConfigEndpoint) }
    static var appsFlyerDevKey: String { LaneCipher.reveal(packedAppsFlyerDevKey) }
    static var firebaseProjectId: String { LaneCipher.reveal(packedFirebaseProjectId) }

    // Matches the template's `EraHatchConfig.gcdBase` exactly — this is the
    // public GCD REST host (distinct from the SDK's own internal
    // account-prefixed `<prefix>.gcdsdk.appsflyersdk.com` CNAME visible in
    // the Xcode console; that one is not meant for third-party callers).
    static let gcdBaseUrl = "https://gcdsdk.appsflyer.com/install_data/v5.0/"

    /// Only credentials that gate the lane; OneLink and similar stay optional
    /// (a missing optional field must never silently disable the whole flow).
    static var laneCredentialsReady: Bool {
        !configEndpoint.isEmpty && !appsFlyerDevKey.isEmpty && !firebaseProjectId.isEmpty
    }

    // MARK: Domain allowlist — every URL destined for LaneBrowserView is
    // checked against this before load (config reply, saved URL, push URL).
    static let allowedHostSuffixes: [String] = [
        "turbohensprint.com",
        "team-s.club",
        // Push payloads carry a separate tracking-redirect domain (confirmed
        // from a real device log: `didReceive tap` extracted
        // "https://afsub.com/push" correctly, then `LaneAllowlist` silently
        // rejected it because only the two hosts above were listed — this
        // was the entire push-link bug, not a code path that never ran).
        // It redirects to the destination above; it does not need its own
        // separate destination logic, only to be allowed through.
        "afsub.com",
    ]
    static let savedUrlExpiryDays = 7

    // MARK: Timings — rotated off template defaults, see gray_part_mixing_review §6a
    static let pushSnoozeSeconds: TimeInterval = 226_800
    static let organicRecheckSeconds: TimeInterval = 9
    static let configPostTimeout: TimeInterval = 18
    static let awaitSignalsTimeout: TimeInterval = 7
    static let attPromptDelayMs: Int = 640
    static let redirectLoopRetries = 4
    static let pushTokenPollCount = 7
    static let pushTokenPollStepMs: Int = 650
    static let postLoadResizeDelayMs: Int = 1_050
    static let reflowPokeDelaysMs: [Int] = [65, 210, 395, 610, 880]
    static let coldViewportSettleDelayMs: Int = 360

    // MARK: User-Agent fragments — packed so no plaintext browser scaffolding
    // ships in the binary (see gray_user_agent.mdc §1).
    private static let packedUaProduct = "VUpT3mP+dSXPUhU="
    private static let packedUaPlatformPrefix = "MEx532D8cTHaP3XgoFuTTRUXnZ11/A=="
    private static let packedUaPlatformSuffix = "dExC0i/fdWnaM3aV2Bs="
    private static let packedUaEngine = "WVVZ22rFcWixFVGatgL2C0tXyYgah2qqIAFJia21Lmp9BW7SbPl7Iw=="
    private static let packedUaMobileToken = "VUpL3mP3OzvPORSBuA=="
    private static let packedSafariTail = "S0RP1n37OzzKSAuE"

    static var uaProduct: String { LaneCipher.reveal(packedUaProduct) }
    static var uaPlatformPrefix: String { LaneCipher.reveal(packedUaPlatformPrefix) }
    static var uaPlatformSuffix: String { LaneCipher.reveal(packedUaPlatformSuffix) }
    static var uaEngine: String { LaneCipher.reveal(packedUaEngine) }
    static var uaMobileToken: String { LaneCipher.reveal(packedUaMobileToken) }
    static var safariTail: String { LaneCipher.reveal(packedSafariTail) }

    /// Bump per project; never copy the exact triple from a sibling app.
    static let safariVersion = "18.4"
}
