import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var steps = StepTracker()
    @State private var isLoading = true

    var body: some View {
        ZStack {
            if isLoading {
                LoadingView {
                    AppDelegate.loadingScreenVisible = false
                    lockPortrait()
                    withAnimation(.easeInOut(duration: 0.4)) { isLoading = false }
                }
                .transition(.opacity)
            } else {
                MainTabView()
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
        .onAppear { steps.start { model.updateDeviceSteps($0) } }
    }
}

/// Forces the window to snap to portrait right after loading completes.
private func lockPortrait() {
    if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
    }
    UIApplication.shared.windows.first?.rootViewController?
        .setNeedsUpdateOfSupportedInterfaceOrientations()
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
