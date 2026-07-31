import Foundation
import CryptoKit

/// Reveals packed configuration strings that ship base64-wrapped in the binary.
///
/// The unwrap key is derived from the bundle identifier, so a packed value
/// copied into a different app decodes to garbage.
enum LaneCipher {

    /// Mixed into the key material so the derivation is unique to this app.
    private static let pepper = "91c081d26cf6109b586ae329f8c37115"

    private static let keyStride = 17
    private static let keyOffset = 5

    private static let key: [UInt8] = {
        let seed = (Bundle.main.bundleIdentifier ?? "") + pepper
        return Array(SHA256.hash(data: Data(seed.utf8)))
    }()

    /// Unwraps a packed value. Returns an empty string when the payload is
    /// malformed, which every caller treats as "capability unavailable".
    static func reveal(_ packed: String) -> String {
        guard !packed.isEmpty, let blob = Data(base64Encoded: packed) else { return "" }
        let material = key
        guard !material.isEmpty else { return "" }

        var plain = [UInt8](repeating: 0, count: blob.count)
        for index in 0..<blob.count {
            let slot = (index * keyStride + keyOffset) % material.count
            plain[index] = blob[index] ^ material[slot]
        }
        return String(decoding: plain, as: UTF8.self)
    }
}
