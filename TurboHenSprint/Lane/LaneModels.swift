import Foundation

/// Routing state persisted across launches — mirrors the three-state gate
/// machine (`LaneRouter`): `.fresh` (never resolved), `.web` (webview lane),
/// `.game` (native lane).
enum LaneRoute: String {
    case fresh
    case web
    case game
}

/// Parsed response from the config endpoint.
struct LaneReply {
    let granted: Bool
    let destination: String?
    let expires: TimeInterval?

    static let denied = LaneReply(granted: false, destination: nil, expires: nil)

    static func parse(data: Data?, statusCode: Int) -> LaneReply {
        guard statusCode == 200, let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["ok"] as? Bool == true,
              let url = json["url"] as? String, !url.isEmpty
        else { return .denied }
        let expires = (json["expires"] as? NSNumber)?.doubleValue
        return LaneReply(granted: true, destination: url, expires: expires)
    }
}
