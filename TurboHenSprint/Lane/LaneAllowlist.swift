import Foundation

/// Host filter for every URL that can reach `LaneBrowserView`: the config
/// reply, a saved/cached URL, and a push-tap destination.
///
/// Domain allowlisting is intentionally DISABLED — any URL the backend
/// returns (or any push payload delivers) is allowed through, so an
/// operator can point traffic at a fresh domain from the config without
/// having to also ship a client update to add the new host to a list. The
/// previous (allowlist-based) implementation caused a "stale URL keeps
/// opening" bug whenever the operator flipped the config to a new domain:
/// the fresh reply silently failed this check, and the router fell back
/// to the last cached URL under a known-good host.
///
/// The only remaining constraint is well-formedness — a value that cannot
/// even be parsed as an HTTP(S) URL with a host is still rejected, because
/// handing garbage to `WKWebView.load(URLRequest(url:))` produces an
/// immediate load failure that looks (to the user) like "the app crashed
/// the browser".
enum LaneAllowlist {
    static func isAllowed(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else { return false }
        return true
    }
}
