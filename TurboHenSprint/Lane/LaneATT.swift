import Foundation
import AppTrackingTransparency
import AdSupport

/// App Tracking Transparency gate. Must be requested only after the app is
/// `.active` — iOS silently drops the prompt if called too early relative
/// to the first frame.
enum LaneATT {
    private static var requested = false

    @discardableResult
    static func requestAfterFirstFrame() async -> Bool {
        guard !requested else { return isGranted }
        requested = true
        try? await Task.sleep(nanoseconds: UInt64(LaneSettings.attPromptDelayMs) * 1_000_000)
        let status = await ATTrackingManager.requestTrackingAuthorization()
        return status == .authorized
    }

    static var isGranted: Bool {
        ATTrackingManager.trackingAuthorizationStatus == .authorized
    }

    /// `sub_id_10` in the config body — omitted entirely unless ATT was
    /// explicitly granted (never sent on denied/unknown/restricted).
    static var idfaIfGranted: String? {
        guard isGranted else { return nil }
        let idfa = ASIdentifierManager.shared().advertisingIdentifier.uuidString
        return idfa == "00000000-0000-0000-0000-000000000000" ? nil : idfa
    }
}

private extension ATTrackingManager {
    static func requestTrackingAuthorization() async -> ATTrackingManager.AuthorizationStatus {
        await withCheckedContinuation { continuation in
            ATTrackingManager.requestTrackingAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}
