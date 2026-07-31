import SwiftUI

/// Renders whatever `LaneRouter` decided: the game, the web lane (behind a
/// one-time permission gate), or the offline screen.
struct LaneHostView: View {
    let destination: LaneDestination
    let onRetry: () -> Void

    @State private var permitResolved = false
    @State private var showPermit = false

    var body: some View {
        switch destination {
        case .game:
            MainTabView()
                .preferredColorScheme(.light)
        case .offline:
            LaneOfflineView(onRetry: onRetry)
        case .web(let url, let coldStart):
            if !permitResolved {
                Color.black.ignoresSafeArea()
                    .task { await resolvePermitGate() }
            } else if showPermit {
                LanePermitView { showPermit = false }
            } else {
                LaneBrowserView(url: url, coldStart: coldStart)
            }
        }
    }

    private func resolvePermitGate() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-lanePermitForce") {
            showPermit = true
            permitResolved = true
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-lanePermitSkip") {
            showPermit = false
            permitResolved = true
            return
        }
        #endif
        showPermit = await LaneSignals.shared.shouldOfferPermitScreen()
        permitResolved = true
    }
}
