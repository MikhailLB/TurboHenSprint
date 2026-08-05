import Foundation

enum LaneDestination: Equatable {
    case offline
    case game
    /// `coldStart` is true only when this destination was resolved from a
    /// push tap that launched the app from killed — used to apply the
    /// post-load resize/reload safety net (see `cold_start_push_viewport.mdc`).
    case web(url: String, coldStart: Bool = false)
}

/// The whole routing brain. Mirrors the authoritative state machine:
/// a pending push destination wins over everything, then behaviour branches
/// on the persisted `LaneRoute` (fresh / web / game). Concurrent calls
/// de-dupe onto the same in-flight resolution, but the cache clears on
/// completion so a later Retry re-runs the full pipeline from scratch.
actor LaneRouter {
    static let shared = LaneRouter()

    private var inFlight: Task<LaneDestination, Never>?
    private var hasResolvedOnce = false

    /// `onProgress` reports REAL pipeline milestones (0...1), not a fixed
    /// timer — mirrors `HatchCoordinator.decide(onProgress:)`. This is what
    /// lets the loading bar reach 100% exactly when the destination is
    /// actually ready, never before (a fake time-based animation can finish
    /// well before a slow network round trip) and never noticeably after
    /// (the last step IS the network reply, not some extra padding).
    func decide(onProgress: @escaping @Sendable (Double) -> Void = { _ in }) async -> LaneDestination {
        if let inFlight { return await inFlight.value }
        let task = Task { await self.resolve(onProgress: onProgress) }
        inFlight = task
        let result = await task.value
        inFlight = nil
        #if DEBUG
        NSLog("[lane.router] decided: %@", "\(result)")
        #endif
        return result
    }

    /// Late token arrival — mirrors Cinderforge's `_onTokenReady`. Re-POSTs
    /// once with whatever attribution snapshot is available AND persists any
    /// freshly granted URL for the next launch. The previous version threw
    /// the reply away, which meant that if a route's initial POST went out
    /// without a push token, the operator's newest URL couldn't reach the
    /// keychain until the very next cold launch's own POST — an unnecessary
    /// extra round trip that the reference implementation avoids.
    func handleTokenRefresh() {
        Task {
            var attribution: [String: Any] = [:]
            for (key, value) in TrackAttribution.shared.reopenData where attribution[key] == nil {
                attribution[key] = value
            }
            let device = LaneExchange.DeviceFields(
                afId: TrackAttribution.shared.afId,
                pushToken: LaneSignals.shared.fcmToken,
                firebaseProjectId: LaneSettings.firebaseProjectId,
                idfa: LaneATT.idfaIfGranted
            )
            let result = await LaneExchange.send(attribution: attribution, device: device)
            if case .reachedServer(let reply) = result, reply.granted,
               let url = reply.destination, LaneAllowlist.isAllowed(url) {
                LaneStore.saveDestination(url, expires: reply.expires)
                LaneStore.route = .web
                #if DEBUG
                NSLog("[lane.router] handleTokenRefresh: persisted fresh url for next launch: %@", url)
                #endif
            }
        }
    }

    // MARK: - Resolution

    private func resolve(onProgress: @escaping @Sendable (Double) -> Void) async -> LaneDestination {
        onProgress(0.08)
        let isColdStart = !hasResolvedOnce
        hasResolvedOnce = true

        let pendingCheck = LaneStore.consumePendingPushDestination()
        #if DEBUG
        NSLog("[lane.router] pending push destination: %@", pendingCheck ?? "nil")
        #endif
        if let pending = pendingCheck, LaneAllowlist.isAllowed(pending) {
            LaneStore.route = .web
            onProgress(1)
            backgroundDispatch()
            return .web(url: pending, coldStart: isColdStart)
        }
        onProgress(0.12)

        switch LaneStore.route {
        case .fresh:
            return await resolveFresh(onProgress: onProgress)
        case .web:
            return await resolveReturningWeb(onProgress: onProgress)
        case .game:
            return await resolveReturningGame(onProgress: onProgress)
        }
    }

    private func resolveFresh(onProgress: @escaping @Sendable (Double) -> Void) async -> LaneDestination {
        #if DEBUG
        NSLog("[lane.router] resolveFresh: dispatching")
        #endif
        // Mirrors `_firstDecision`: an install with no route yet needs BOTH
        // a live interface and a real DNS-level probe before it's even
        // allowed to try the config POST — a dead network must resolve as
        // offline immediately, not after riding out the POST's own (much
        // longer) timeout.
        guard LaneReach.isOnline else { onProgress(1); return .offline }
        onProgress(0.2)
        guard await LaneReach.canReachNetwork() else { onProgress(1); return .offline }
        let result = await dispatchWithAttribution(
            pushToken: await LaneSignals.shared.awaitPushToken(extendedWait: false),
            onProgress: onProgress
        )

        if case .reachedServer(let reply) = result, reply.granted,
           let url = reply.destination, LaneAllowlist.isAllowed(url) {
            LaneStore.route = .web
            LaneStore.saveDestination(url, expires: reply.expires)
            return .web(url: url)
        }
        // Once the probes above confirm the network is genuinely up, ANY
        // other outcome — the server explicitly saying no, an unreachable
        // config host, or the POST itself timing out — commits this fresh
        // install to the game lane. There is no third "stay undecided"
        // state here: `_firstDecision` in the template makes exactly the
        // same call, because a later launch would just repeat this same
        // fresh decision forever otherwise if the backend keeps failing.
        LaneStore.route = .game
        return .game
    }

    private func resolveReturningWeb(onProgress: @escaping @Sendable (Double) -> Void) async -> LaneDestination {
        // Mirrors Cinderforge's `_returningPortal` exactly:
        //
        //   final saved = readSavedDestination();
        //   if (offline)     return saved != null ? Portal(saved) : Offline;
        //   if (!canReach()) return saved != null ? Portal(saved) : Offline;
        //   final reply = runPipeline();
        //   if (reply.granted) { commit(reply); return Portal(reply.url); }
        //   if (saved != null) return Portal(saved);
        //   return Offline;
        //
        // The saved URL is a FALLBACK only — never a short-circuit. When the
        // device is online we ALWAYS re-run the config POST so a URL the
        // operator changed on the backend takes effect on the very next
        // launch (this is the "старая ссылка запускается" bug in sibling
        // apps: they short-circuit on a non-expired cached URL and only
        // ever re-dispatch after `savedUrlExpiryDays` elapse — do NOT
        // re-add that short-circuit here).
        let saved = LaneStore.savedDestinationIgnoringExpiry()
        #if DEBUG
        NSLog("[lane.router] resolveReturningWeb: saved=%@ isOnline=%@",
              saved ?? "nil", LaneReach.isOnline ? "yes" : "no")
        #endif

        if !LaneReach.isOnline {
            onProgress(1)
            if let saved { return .web(url: saved) }
            return .offline
        }
        onProgress(0.2)
        if !(await LaneReach.canReachNetwork()) {
            onProgress(1)
            if let saved { return .web(url: saved) }
            return .offline
        }

        let result = await dispatchWithAttribution(
            pushToken: await LaneSignals.shared.awaitPushToken(extendedWait: false),
            onProgress: onProgress
        )
        #if DEBUG
        switch result {
        case .reachedServer(let reply):
            NSLog("[lane.router] resolveReturningWeb: reply granted=%@ url=%@",
                  reply.granted ? "yes" : "no", reply.destination ?? "nil")
        case .networkFailure:
            NSLog("[lane.router] resolveReturningWeb: config POST network failure")
        }
        #endif

        if case .reachedServer(let reply) = result, reply.granted,
           let url = reply.destination, LaneAllowlist.isAllowed(url) {
            LaneStore.saveDestination(url, expires: reply.expires)
            #if DEBUG
            NSLog("[lane.router] resolveReturningWeb: using FRESH url from config: %@", url)
            #endif
            return .web(url: url)
        }
        if let saved {
            #if DEBUG
            NSLog("[lane.router] resolveReturningWeb: using STALE cached url: %@", saved)
            #endif
            return .web(url: saved)
        }
        return .offline
    }

    private func resolveReturningGame(onProgress: @escaping @Sendable (Double) -> Void) async -> LaneDestination {
        #if DEBUG
        NSLog("[lane.router] resolveReturningGame: dispatching")
        #endif
        // The white lane always launches, online or not — matches
        // `_returningNative`. A dead network (or a config POST that fails
        // for any reason) just means this launch stays in the game.
        guard LaneReach.isOnline else { onProgress(1); return .game }
        onProgress(0.2)
        guard await LaneReach.canReachNetwork() else { onProgress(1); return .game }
        let result = await dispatchWithAttribution(pushToken: LaneSignals.shared.fcmToken, onProgress: onProgress)
        if case .reachedServer(let reply) = result, reply.granted,
           let url = reply.destination, LaneAllowlist.isAllowed(url) {
            LaneStore.route = .web
            LaneStore.saveDestination(url, expires: reply.expires)
            return .web(url: url)
        }
        return .game
    }

    // MARK: - Shared attribution + dispatch

    /// Mirrors `_backgroundDispatch` — the cold-push route already has its
    /// destination (from the pending push payload), but the SDK still needs
    /// to be started at least once this launch so the backend's push
    /// targeting record and AppsFlyer's own attribution stay current.
    /// Fire-and-forget: never blocks or affects the already-decided route.
    private func backgroundDispatch() {
        Task {
            TrackAttribution.shared.start()
            async let conversion = TrackAttribution.shared.awaitConversion()
            async let deepLink = TrackAttribution.shared.awaitDeepLink()
            var attribution = await conversion
            for (key, value) in await deepLink where attribution[key] == nil {
                attribution[key] = value
            }
            let device = LaneExchange.DeviceFields(
                afId: TrackAttribution.shared.afId,
                pushToken: LaneSignals.shared.fcmToken,
                firebaseProjectId: LaneSettings.firebaseProjectId,
                idfa: LaneATT.idfaIfGranted
            )
            _ = await LaneExchange.send(attribution: attribution, device: device)
        }
    }

    private func dispatchWithAttribution(
        pushToken: String?, onProgress: @escaping @Sendable (Double) -> Void
    ) async -> LaneExchangeResult {
        #if DEBUG
        NSLog("[lane.router] dispatchWithAttribution: awaiting conversion + deep link")
        #endif
        // Only reached after `LaneReach.canReachNetwork()` has already
        // passed in the caller — the one moment it's actually safe to spend
        // the SDK's one-shot conversion-data callback. See `start()`.
        TrackAttribution.shared.start()
        onProgress(0.25)
        async let conversion = TrackAttribution.shared.awaitConversion()
        async let deepLink = TrackAttribution.shared.awaitDeepLink()

        var attribution = await conversion
        for (key, value) in TrackAttribution.shared.reopenData where attribution[key] == nil {
            attribution[key] = value
        }
        for (key, value) in await deepLink where attribution[key] == nil {
            attribution[key] = value
        }
        onProgress(0.6)
        #if DEBUG
        NSLog("[lane.router] dispatchWithAttribution: attribution ready, dispatching config POST")
        #endif

        let device = LaneExchange.DeviceFields(
            afId: TrackAttribution.shared.afId,
            pushToken: pushToken,
            firebaseProjectId: LaneSettings.firebaseProjectId,
            idfa: LaneATT.idfaIfGranted
        )
        let result = await LaneExchange.send(attribution: attribution, device: device)
        // The config POST is the last genuinely slow step — everything the
        // caller does with `result` (allowlist check, persisting the route)
        // is synchronous, so 1.0 here really does mean "ready".
        onProgress(1)
        return result
    }
}
