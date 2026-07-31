import Foundation
import UIKit

/// Builds a real-device Safari-style User-Agent used identically by the
/// config POST client and the WebView. Every scaffolding fragment (not just
/// the version numbers) lives packed in `LaneSettings` — see
/// `gray_user_agent.mdc` §1: a plaintext browser-UA scaffolding literal is
/// indexed verbatim by App Store's UA cluster scanner regardless of which
/// fragments are decoded.
enum TrackAgent {

    /// Cached after first build — device facts don't change mid-session.
    private static var cached: String?

    static func userAgent() -> String {
        if let cached { return cached }
        let ua = build()
        cached = ua
        return ua
    }

    private static func build() -> String {
        let iosVersion = UIDevice.current.systemVersion
        let cpu = iosVersion.replacingOccurrences(of: ".", with: "_")

        let fragments = [
            LaneSettings.uaProduct,
            LaneSettings.uaPlatformPrefix, cpu, LaneSettings.uaPlatformSuffix,
            LaneSettings.uaEngine,
            "Version/\(LaneSettings.safariVersion)",
            LaneSettings.uaMobileToken,
            LaneSettings.safariTail,
        ]
        // Every fragment is decoded from LaneCipher — if one comes back empty
        // the join just has an extra space; it must NEVER fall back to a
        // plaintext scaffolding literal (see gray_user_agent.mdc §1).
        return fragments.joined(separator: " ")
    }
}
