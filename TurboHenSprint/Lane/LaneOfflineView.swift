import SwiftUI

/// No-connectivity screen. `onRetry` re-runs the full boot pipeline from a
/// fresh state — never patches state in place.
struct LaneOfflineView: View {
    var onRetry: () -> Void

    @State private var retrying = false
    @State private var stillOffline = false

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let buttonWidth: CGFloat = landscape
                ? geo.size.width * 0.35
                : min(max(geo.size.width * 0.70, 220), 380)

            ZStack {
                Theme.ink.ignoresSafeArea()
                LinearGradient(colors: [Theme.indigo, Theme.ink], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                VStack(spacing: landscape ? 16 : 24) {
                    ZStack {
                        Circle().fill(.white.opacity(0.08)).frame(width: 116, height: 116)
                        Image(systemName: "wifi.slash")
                            .font(.system(size: 46, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                    }

                    VStack(spacing: 10) {
                        Text("NO INTERNET CONNECTION")
                            .font(Theme.title(landscape ? 19 : 22))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)

                        Text(stillOffline ? "Still no connection — try again" : "Check your connection and try again")
                            .font(Theme.body(15))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.horizontal, 28)

                    Button(action: retry) {
                        HStack(spacing: 8) {
                            if retrying { ProgressView().tint(.white) }
                            Text("Retry")
                        }
                        .font(Theme.headline(16))
                        .foregroundStyle(.white)
                        .frame(width: buttonWidth)
                        .padding(.vertical, 15)
                        .background(Theme.candy, in: Capsule())
                    }
                    .disabled(retrying)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .ignoresSafeArea()
    }

    /// Never calls `onRetry()` on faith — confirms real connectivity with an
    /// actual network probe FIRST (`NWPathMonitor`'s cached snapshot can lag
    /// the true state by a beat right after Wi-Fi/VPN comes back). If still
    /// offline, resets back to a tappable "Retry" instead of leaving the
    /// button stuck disabled forever — the button itself never had a path
    /// back to `retrying = false` before this, so a tap while still offline
    /// permanently bricked it even after the network genuinely came back.
    private func retry() {
        guard !retrying else { return }
        retrying = true
        stillOffline = false
        Task {
            let online = await LaneReach.canReachNetwork()
            await MainActor.run {
                if online {
                    onRetry()
                } else {
                    retrying = false
                    stillOffline = true
                }
            }
        }
    }
}
