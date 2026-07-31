import Foundation

/// Result of a config POST attempt. `LaneRouter` treats a definite server
/// reply with no destination and an outright network failure identically —
/// both just mean "no destination from this POST" (mirrors `HatchExchange`
/// in the Flutter template, which turns every failure mode, including a
/// caught network exception, into the same `HatchReply.rejected(...)`).
/// The distinction only matters to `#if DEBUG` logging.
enum LaneExchangeResult {
    case reachedServer(LaneReply)
    case networkFailure
}

/// Dispatches the config POST. Mirrors the authoritative contract: one flat
/// JSON body, AppsFlyer's attribution payload passed through unmodified,
/// device-side fields added last (overwriting on key collision), optional
/// fields omitted entirely (never sent as `""`/`null`) when not ready.
enum LaneExchange {

    struct DeviceFields {
        let afId: String
        let pushToken: String?
        let firebaseProjectId: String?
        let idfa: String?
    }

    static func send(attribution: [String: Any], device: DeviceFields) async -> LaneExchangeResult {
        guard LaneSettings.laneCredentialsReady, let url = URL(string: LaneSettings.configEndpoint) else {
            return .networkFailure
        }

        var body = attribution
        body["af_id"] = device.afId
        body["bundle_id"] = LaneSettings.bundleId
        body["os"] = "iOS"
        body["store_id"] = LaneSettings.platformStoreId
        body["locale"] = Self.deviceLocale()

        // push_token and firebase_project_id travel together — the backend
        // can't target a device for push with one but not the other, so a
        // missing token means BOTH are omitted, never an empty/static value.
        if let token = device.pushToken, !token.isEmpty {
            body["push_token"] = token
            if let fid = device.firebaseProjectId, !fid.isEmpty { body["firebase_project_id"] = fid }
        }
        if let idfa = device.idfa, !idfa.isEmpty { body["sub_id_10"] = idfa }

        #if DEBUG
        NSLog("[lane.exchange] request body: %@", "\(body)")
        NSLog("[lane.exchange] user-agent: %@", TrackAgent.userAgent())
        #endif

        var request = URLRequest(url: url, timeoutInterval: LaneSettings.configPostTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(TrackAgent.userAgent(), forHTTPHeaderField: "User-Agent")
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return .networkFailure }
        request.httpBody = payload

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .networkFailure }
            #if DEBUG
            NSLog("[lane.exchange] response %d: %@", http.statusCode, String(data: data, encoding: .utf8) ?? "")
            #endif
            return .reachedServer(LaneReply.parse(data: data, statusCode: http.statusCode))
        } catch {
            #if DEBUG
            NSLog("[lane.exchange] request failed: %@", "\(error)")
            #endif
            return .networkFailure
        }
    }

    /// Plain `language_REGION` (e.g. `en_US`) — `Locale.current.identifier`
    /// can carry simulator/device Unicode extension subtags (`@rg=...`) that
    /// the backend doesn't expect.
    private static func deviceLocale() -> String {
        let locale = Locale.current
        let language = locale.language.languageCode?.identifier ?? "en"
        guard let region = locale.language.region?.identifier else { return language }
        return "\(language)_\(region)"
    }
}
