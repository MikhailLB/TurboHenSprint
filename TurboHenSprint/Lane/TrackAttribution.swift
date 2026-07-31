import Foundation
import AppsFlyerLib

/// Wraps AppsFlyer install conversion data + deferred deep linking behind
/// two async waits that `LaneRouter` composes with the config POST.
///
/// Passes through every key AppsFlyer delivers unmodified — the parameter
/// list varies per install source and the backend needs the raw payload.
final class TrackAttribution: NSObject {
    static let shared = TrackAttribution()

    private var conversionResume: ResumeOnce<[String: Any]>?
    private var deepLinkResume: ResumeOnce<[String: Any]>?
    private var latestConversionData: [String: Any] = [:]
    private var hasStarted = false
    /// Populated by `onAppOpenAttribution` — a *direct* (non-deferred)
    /// re-open attribution, e.g. a returning install tapping a fresh OneLink.
    /// Merged into the config body with lower priority than fresh install
    /// data but higher than the deep-link payload, matching the template's
    /// `_reopen` field.
    private var latestReopenData: [String: Any] = [:]

    private override init() { super.init() }

    /// Configures the SDK — dev key, delegates — but does NOT start
    /// tracking. Safe to call unconditionally at app launch: nothing here
    /// touches the network.
    func bootstrap() {
        guard LaneSettings.laneCredentialsReady else { return }
        let lib = AppsFlyerLib.shared()
        lib.appsFlyerDevKey = LaneSettings.appsFlyerDevKey
        lib.appleAppID = LaneSettings.iosStoreId
        lib.delegate = self
        lib.deepLinkDelegate = self
        #if DEBUG
        lib.isDebug = true
        #endif
    }

    /// Actually starts the SDK's tracking session — mirrors the template's
    /// `FlightAttribution.start()` (`_startFuture ??= _start()`), which is
    /// only ever called from `awaitSignals()`, itself only reached AFTER
    /// `HatchCoordinator` has confirmed `probe.canReachNetwork()`.
    ///
    /// This must NOT run at app launch unconditionally: `lib.start()`
    /// fires the SDK's Config-1 fetch immediately, and its conversion-data
    /// delegate (`onConversionDataSuccess`/`onConversionDataFail`) is a
    /// ONE-SHOT callback for the entire process lifetime — calling `start()`
    /// while genuinely offline burns that one shot on a guaranteed failure,
    /// and no amount of retrying later in the same launch can get it back
    /// (confirmed on-device: `onConversionDataFail` fires within
    /// milliseconds of an offline `start()`, well before any router logic
    /// runs). Idempotent — later calls are no-ops, same as the template.
    func start() {
        guard !hasStarted, LaneSettings.laneCredentialsReady else { return }
        hasStarted = true
        AppsFlyerLib.shared().start()
    }

    var afId: String { AppsFlyerLib.shared().getAppsFlyerUID() }

    /// Snapshot of the latest `onAppOpenAttribution` payload, if any —
    /// read (not awaited) at dispatch time, same as the template's `_reopen`
    /// (there's no dedicated timeout/wait for it; it either already arrived
    /// or it didn't).
    var reopenData: [String: Any] { latestReopenData }

    /// Resolves with the install conversion payload, retrying once through
    /// the GCD fallback if AppsFlyer reports a first-run "Organic"
    /// false-positive, OR if the delegate never produced any data at all —
    /// most commonly because THIS install's one-shot conversion fetch
    /// happened to run while the device had no internet (see
    /// `onConversionDataFail` below): AppsFlyer's delegate fires at most
    /// once per process launch and will not call back again this session
    /// even once connectivity returns, so a OneLink click's real
    /// attribution would otherwise be lost for good the moment a Retry
    /// re-runs this pipeline. Resolves with `[:]` if the delegate never
    /// calls back within the timeout AND the GCD fallback also fails —
    /// never hangs the boot pipeline.
    ///
    /// Built on a plain `ResumeOnce` timer instead of a `TaskGroup`-based
    /// race: a `withCheckedContinuation` that a delegate callback may never
    /// resume is NOT cancellable, and `withTaskGroup` will not return until
    /// every child task finishes — racing an unresumed continuation inside
    /// a task group hangs forever even after the timeout task "wins".
    func awaitConversion() async -> [String: Any] {
        let data = await withCheckedContinuation { (continuation: CheckedContinuation<[String: Any], Never>) in
            let resume = ResumeOnce(continuation)
            if !latestConversionData.isEmpty {
                resume.fire(latestConversionData)
                return
            }
            conversionResume = resume
            Task {
                try? await Task.sleep(nanoseconds: UInt64(LaneSettings.awaitSignalsTimeout * 1_000_000_000))
                resume.fire([:])
            }
        }
        if (data["af_status"] as? String) == "Organic" {
            try? await Task.sleep(nanoseconds: UInt64(LaneSettings.organicRecheckSeconds * 1_000_000_000))
            return await fetchGcdFallback() ?? data
        }
        guard data.isEmpty else { return data }
        return await fetchGcdFallback() ?? data
    }

    func awaitDeepLink() async -> [String: Any] {
        await withCheckedContinuation { (continuation: CheckedContinuation<[String: Any], Never>) in
            let resume = ResumeOnce(continuation)
            deepLinkResume = resume
            Task {
                try? await Task.sleep(nanoseconds: UInt64(LaneSettings.awaitSignalsTimeout * 1_000_000_000))
                resume.fire([:])
            }
        }
    }

    // MARK: Organic false-positive / offline-first-attempt fallback
    // (see gray_flow_lessons.md — GCD retry)

    /// Hits AppsFlyer's own "Get Conversion Data" REST endpoint directly —
    /// the exact same request their SDK's delegate would have made. Used
    /// whenever `awaitConversion()` has nothing usable yet: either the
    /// classic organic-false-positive case, or the delegate simply never
    /// producing data at all. By the time this runs, `LaneRouter` has
    /// already confirmed the network is up (`LaneReach.canReachNetwork()`),
    /// so this is a legitimate second attempt, not a blind retry into a
    /// still-dead connection.
    ///
    /// One retry after a short pause: confirmed on-device that the exact
    /// instant general connectivity comes back is not always the exact
    /// instant THIS specific host resolves again — a DNS negative-cache
    /// entry for `gcdsdk.appsflyersdk.com` from the earlier failed attempt
    /// can outlive the couple hundred ms it takes `LaneExchange`'s own POST
    /// (a different host) to succeed right after. If BOTH attempts still
    /// fail, the underlying error is logged in full (not just "failed") —
    /// a `-1009`/`-1003` persisting well after the app's own config host
    /// has already started responding points at something specifically
    /// blocking `appsflyersdk.com` (VPN, Private Relay, a DNS-level
    /// tracker blocklist) rather than a genuine lack of connectivity.
    private func fetchGcdFallback() async -> [String: Any]? {
        // Same construction as the template's `_fetchGcd`: `app_id` is the
        // PLAIN numeric App Store id (not the `id`-prefixed `platformStoreId`
        // used elsewhere), passed as a query param alongside `device_id`,
        // with the dev key on the `Authorization` header — not a `devkey`
        // query param, and not the SDK-internal `appsflyersdk.com` host.
        let base = LaneSettings.gcdBaseUrl
        let sep = base.contains("?") ? "&" : "?"
        guard let url = URL(
            string: "\(base)\(sep)app_id=\(LaneSettings.iosStoreId)&device_id=\(afId)"
        ) else { return nil }

        var request = URLRequest(url: url, timeoutInterval: LaneSettings.configPostTimeout)
        request.setValue("Bearer \(LaneSettings.appsFlyerDevKey)", forHTTPHeaderField: "Authorization")

        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    #if DEBUG
                    NSLog(
                        "[lane.attribution] GCD fallback non-200: %@",
                        "\((response as? HTTPURLResponse)?.statusCode ?? -1)"
                    )
                    #endif
                    continue
                }
                #if DEBUG
                NSLog("[lane.attribution] GCD fallback data: %@", "\(json)")
                #endif
                // Cache it — a later call this same session (e.g.
                // `handleTokenRefresh`, or another offline→Retry cycle)
                // should reuse this real result instead of hitting GCD again.
                latestConversionData = json
                return json
            } catch {
                #if DEBUG
                NSLog("[lane.attribution] GCD fallback attempt %d failed: %@", attempt + 1, "\(error)")
                #endif
            }
        }
        return nil
    }
}

extension TrackAttribution: AppsFlyerLibDelegate {
    func onConversionDataSuccess(_ data: [AnyHashable: Any]) {
        let payload = data.reduce(into: [String: Any]()) { acc, pair in
            if let key = pair.key as? String { acc[key] = pair.value }
        }
        latestConversionData = payload
        #if DEBUG
        NSLog("[lane.attribution] onConversionDataSuccess: %@", "\(payload)")
        #endif
        conversionResume?.fire(payload)
        conversionResume = nil
    }

    func onConversionDataFail(_ error: Error) {
        #if DEBUG
        NSLog("[lane.attribution] onConversionDataFail: %@", "\(error)")
        #endif
        conversionResume?.fire([:])
        conversionResume = nil
    }

    /// Fires for a *direct* re-open attribution — e.g. the app is already
    /// installed and the user taps a fresh OneLink. This is the mechanism
    /// that carries deep-link data for a returning install WITHOUT Universal
    /// Links / Associated Domains: AppsFlyer resolves it itself (fingerprint
    /// + click-session matching on their servers), no custom URL scheme or
    /// `NSUserActivity` handoff required on our side.
    func onAppOpenAttribution(_ attributionData: [AnyHashable: Any]) {
        let payload = attributionData.reduce(into: [String: Any]()) { acc, pair in
            if let key = pair.key as? String { acc[key] = pair.value }
        }
        latestReopenData = payload
        #if DEBUG
        NSLog("[lane.attribution] onAppOpenAttribution: %@", "\(payload)")
        #endif
    }

    func onAppOpenAttributionFailure(_ error: Error) {
        #if DEBUG
        NSLog("[lane.attribution] onAppOpenAttributionFailure: %@", "\(error)")
        #endif
    }
}

extension TrackAttribution: DeepLinkDelegate {
    func didResolveDeepLink(_ result: DeepLinkResult) {
        guard result.status == .found, let deepLink = result.deepLink else {
            deepLinkResume?.fire([:])
            deepLinkResume = nil
            return
        }
        let payload = deepLink.clickEvent
        deepLinkResume?.fire(payload)
        deepLinkResume = nil
    }
}

/// Resumes a `CheckedContinuation` exactly once, whichever caller — delegate
/// callback or timeout timer — gets there first. Thread-safe: AppsFlyer's
/// delegate callbacks and the timer's `Task` can land on different threads.
final class ResumeOnce<T>: @unchecked Sendable {
    private let continuation: CheckedContinuation<T, Never>
    private let lock = NSLock()
    private var fired = false

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func fire(_ value: T) {
        lock.lock()
        let alreadyFired = fired
        fired = true
        lock.unlock()
        guard !alreadyFired else { return }
        continuation.resume(returning: value)
    }
}
