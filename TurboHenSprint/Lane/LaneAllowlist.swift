import Foundation

/// Host allowlist enforced at every point a URL can reach `LaneBrowserView`:
/// the config reply, a saved/cached URL, and a push-tap destination. See
/// `apple_moderation_hardening.mdc` §6 — a post-release URL router without
/// an allowlist is a Guideline 2.5.2 "changes purpose after review" flag.
enum LaneAllowlist {
    static func isAllowed(_ urlString: String) -> Bool {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return false }
        return LaneSettings.allowedHostSuffixes.contains { suffix in
            host == suffix || host.hasSuffix("." + suffix)
        }
    }
}
