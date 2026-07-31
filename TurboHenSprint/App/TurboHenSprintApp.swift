import SwiftUI

@main
struct TurboHenSprintApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .tint(Theme.purple)
                // Deliberately NOT forced app-wide anymore — the game screens
                // opt into `.light` individually (see RootView/LaneHostView).
                // Forcing it here overrides the whole window's
                // `overrideUserInterfaceStyle`, which also forces the gray
                // lane's WKWebView (and its on-screen keyboard) into light
                // mode regardless of the system theme.
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.persist() }
        }
    }
}
