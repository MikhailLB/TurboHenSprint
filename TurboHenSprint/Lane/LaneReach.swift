import Foundation
import Network

/// Connectivity gate. `isOnline` answers instantly from the path monitor's
/// current snapshot — callers must show the offline screen the moment this
/// is `false`, with no DNS probe first (a probe can hang for seconds while
/// offline, during which a WebView would render its own error page instead).
enum LaneReach {
    private static let monitor = NWPathMonitor()
    private static let queue = DispatchQueue(label: "lane.reach.monitor")
    private static var started = false
    private static var lastPath: NWPath?

    /// Fires the instant connectivity flips, so a screen already on-screen
    /// (the browser) can show the offline state immediately — no DNS probe,
    /// which can hang for seconds while offline and let the WebView render
    /// its own error page first.
    static var onStatusChange: ((Bool) -> Void)?
    /// Fires when the active network INTERFACE changes while the path
    /// stays "satisfied" the whole time — e.g. toggling a VPN, or switching
    /// Wi-Fi networks. `onStatusChange` alone never fires for this, since
    /// both sides of the transition report satisfied; but any connection
    /// already open over the OLD interface can still die outright
    /// (confirmed via `nw_endpoint_flow_failed_with_error ... already
    /// failing` in a device log taken right after enabling a VPN). A
    /// WebView showing a page loaded before the switch has no way to
    /// recover on its own if nothing on the page happens to trigger a new
    /// request — this is what produces a screen that stays blank even
    /// after rotating (rotation only fixes stale SAFE-AREA layout, not an
    /// actually-dead network connection).
    static var onInterfaceChange: (() -> Void)?
    private static var lastInterfaceKey: String?

    static func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { path in
            let wasOnline = lastPath?.status == .satisfied
            let isOnline = path.status == .satisfied
            let interfaceKey = [
                path.usesInterfaceType(.wifi), path.usesInterfaceType(.cellular),
                path.usesInterfaceType(.wiredEthernet), path.usesInterfaceType(.other),
            ].map { $0 ? "1" : "0" }.joined()
            let interfaceChanged = lastPath != nil && wasOnline && isOnline && interfaceKey != lastInterfaceKey
            lastPath = path
            lastInterfaceKey = interfaceKey
            // `NWPathMonitor` calls this handler on `queue` (a background
            // queue), never the main thread. `onStatusChange` closures touch
            // SwiftUI `@State` and `WKWebView` — both are main-thread-only;
            // mutating `@State` off the main thread is undefined behaviour,
            // confirmed on a real device via Main Thread Checker flagging a
            // `WKWebView.url` read from this exact callback. That kind of UB
            // is a very plausible cause of "the window occasionally gets
            // into a corrupted layout state" (issue independent of, and
            // likely compounding, the safe-area staleness fixed elsewhere).
            // Hop to the main thread HERE, once, so every current and future
            // `onStatusChange`/`onInterfaceChange` assignment is safe by
            // construction.
            DispatchQueue.main.async {
                if wasOnline != isOnline {
                    onStatusChange?(isOnline)
                } else if interfaceChanged {
                    onInterfaceChange?()
                }
            }
        }
        monitor.start(queue: queue)
    }

    static var isOnline: Bool {
        start()
        if let lastPath { return lastPath.status == .satisfied }
        // First call can race the monitor's initial snapshot — fall back to
        // a synchronous check rather than reporting a false negative.
        return NWPath.synchronousStatus() == .satisfied
    }

    /// A REAL reachability check, time-boxed so it can never hang — this is
    /// what the offline screen's Retry button uses BEFORE re-running the
    /// pipeline. `isOnline`'s `NWPathMonitor` snapshot can lag the real
    /// network state by a beat right after a Wi-Fi/VPN toggle, which was
    /// letting Retry silently re-decide "still offline" even though the
    /// user had already reconnected by the time they tapped it. Hits a
    /// well-known host (never our own domain — a VPN or a not-yet-
    /// propagated app domain must never yield a false "offline").
    static func canReachNetwork() async -> Bool {
        guard isOnline else { return false }
        for hostUrl in ["https://captive.apple.com/hotspot-detect.html", "https://www.cloudflare.com/cdn-cgi/trace"] {
            guard let url = URL(string: hostUrl) else { continue }
            var request = URLRequest(url: url, timeoutInterval: 3)
            request.httpMethod = "HEAD"
            request.cachePolicy = .reloadIgnoringLocalCacheData
            if let (_, response) = try? await URLSession.shared.data(for: request),
               let httpResponse = response as? HTTPURLResponse, (200...399).contains(httpResponse.statusCode) {
                return true
            }
        }
        return false
    }
}

private extension NWPath {
    /// One-shot synchronous fallback for the narrow window before the
    /// continuous monitor delivers its first update.
    static func synchronousStatus() -> NWPath.Status {
        let semaphore = DispatchSemaphore(value: 0)
        var status: NWPath.Status = .requiresConnection
        let probe = NWPathMonitor()
        probe.pathUpdateHandler = { path in
            status = path.status
            semaphore.signal()
        }
        probe.start(queue: DispatchQueue(label: "lane.reach.probe"))
        _ = semaphore.wait(timeout: .now() + 1.5)
        probe.cancel()
        return status
    }
}
