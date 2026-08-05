import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var steps = StepTracker()
    @State private var isLoading = true
    @State private var routeProgress: Double = 0
    @State private var destination: LaneDestination?

    var body: some View {
        ZStack {
            if isLoading {
                LoadingView(progress: routeProgress) {
                    completeLoading()
                }
                .transition(.opacity)
                .preferredColorScheme(.light)
            } else if let destination {
                LaneHostView(destination: destination, onRetry: restart)
                    .transition(.opacity)
            }

            if let reward = model.newlyUnlocked {
                ZStack {
                    Color.black.opacity(0.5).ignoresSafeArea()
                        .onTapGesture { model.dismissUnlock() }
                    UnlockBanner(reward: reward) { model.dismissUnlock() }
                        .transition(.scale.combined(with: .opacity))
                }
                .zIndex(10)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: model.newlyUnlocked)
        .onAppear {
            resolveRoute()
            LaneSignals.shared.onPushDestination = handlePushTap
            #if DEBUG
            Self.applyDebugOrientationOverride()
            #endif
        }
        // CoreMotion's `CMPedometer` triggers the system "Motion & Fitness"
        // permission prompt the first time `queryPedometerData` /
        // `startUpdates` is called. That prompt belongs to the white
        // (native game) lane only — the gray (web) lane never uses steps
        // and must not surface a fitness prompt during its own launch.
        // Gate the pedometer boot on `destination == .game` so a user
        // routed to `.web` or `.offline` never causes it to fire.
        // `StepTracker.start` is idempotent (guarded by `started`), so a
        // subsequent route change back to `.game` (e.g. after a Retry)
        // won't double-start updates.
        .onChange(of: destination) { _, newValue in
            if case .game = newValue {
                steps.start { model.updateDeviceSteps($0) }
            }
        }
    }

    /// Fired when a push is tapped while the router already has a live
    /// screen on-screen — a cold-start tap is instead consumed inside
    /// `LaneRouter.resolve()` before this view ever appears. Without this
    /// hook the destination was only persisted to `LaneStore`, never shown,
    /// so a warm/background tap silently did nothing until the next relaunch.
    private func handlePushTap(_ url: String) {
        #if DEBUG
        NSLog("[lane.root] handlePushTap: %@", url)
        #endif
        _ = LaneStore.consumePendingPushDestination()
        let dest = LaneDestination.web(url: url, coldStart: false)
        LaneStore.route = .web
        destination = dest
        routeProgress = 1
        applyOrientation(for: dest)
        withAnimation(.easeInOut(duration: 0.4)) { isLoading = false }
    }

    #if DEBUG
    /// QA hook: force a device orientation for screenshotting without
    /// needing accessibility-gated UI automation on the simulator.
    private static func applyDebugOrientationOverride() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-laneForceOrientation"), i + 1 < args.count else { return }
        let mask: UIInterfaceOrientationMask = args[i + 1] == "landscape" ? .landscapeLeft : .portrait
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
            }
            requestOrientationRefresh()
        }
    }
    #endif

    private func resolveRoute() {
        #if DEBUG
        if let forced = Self.debugForcedDestination {
            destination = forced
            routeProgress = 1
            return
        }
        #endif
        Task {
            let result = await LaneRouter.shared.decide(onProgress: { value in
                Task { @MainActor in routeProgress = value }
            })
            await MainActor.run {
                destination = result
                routeProgress = 1
            }
        }
    }

    #if DEBUG
    /// QA hook for screenshotting the permit/offline/browser screens without
    /// needing a real attribution + network round trip. Launch argument
    /// only — never read in a release build.
    private static var debugForcedDestination: LaneDestination? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-laneForce"), i + 1 < args.count else { return nil }
        switch args[i + 1] {
        case "web": return .web(url: "https://web.team-s.club/")
        case "game": return .game
        case "offline": return .offline
        default: return nil
        }
    }
    #endif

    private func completeLoading() {
        guard let destination else { return }
        applyOrientation(for: destination)
        withAnimation(.easeInOut(duration: 0.4)) { isLoading = false }
    }

    private func applyOrientation(for destination: LaneDestination) {
        AppDelegate.orientationLock = (destination == .game) ? .portrait : .all
        if destination == .game { lockPortrait() }
        requestOrientationRefresh()
    }

    private func restart() {
        isLoading = true
        routeProgress = 0
        destination = nil
        AppDelegate.orientationLock = .all
        resolveRoute()
    }
}

/// Forces the window to snap to portrait right after loading completes.
private func lockPortrait() {
    if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
    }
    requestOrientationRefresh()
}

/// Tells the active window's root view controller to re-query
/// `supportedInterfaceOrientations` after `AppDelegate.orientationLock`
/// changes — via the current `UIWindowScene`, not the deprecated
/// `UIApplication.windows`.
private func requestOrientationRefresh() {
    let keyWindow = (UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .first)?.windows.first { $0.isKeyWindow }
    keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
}

struct MainTabView: View {
    @State private var selection = MainTabView.initialTab

    var body: some View {
        TabView(selection: $selection) {
            TodayView()
                .tabItem { Label("Today", systemImage: "house.fill") }.tag(0)
            GoalsView()
                .tabItem { Label("Goals", systemImage: "target") }.tag(1)
            SprintView()
                .tabItem { Label("Sprint", systemImage: "hare.fill") }.tag(2)
            RewardsView()
                .tabItem { Label("Coop", systemImage: "trophy.fill") }.tag(3)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.fill") }.tag(4)
        }
    }

    private static var initialTab: Int {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-startTab"), i + 1 < args.count,
           let n = Int(args[i + 1]) { return n }
        return 0
    }
}
