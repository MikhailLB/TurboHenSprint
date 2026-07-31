import UIKit
import FirebaseCore
import UserNotifications

/// Controls device orientation (portrait-only for the game, all
/// orientations for loading/lane screens) and bootstraps the attribution +
/// push subsystems before the first frame.
class AppDelegate: NSObject, UIApplicationDelegate {

    static var orientationLock: UIInterfaceOrientationMask = .all

    /// `willFinishLaunching` runs BEFORE `didFinishLaunching` — for the exact
    /// notification tap that cold-launches the app, several real-world
    /// reports (and Apple's own delegate docs) agree that registering the
    /// `UNUserNotificationCenterDelegate` inside `didFinishLaunching` can
    /// already be too late to reliably receive that tap's
    /// `didReceive(response:)` call. This is the earliest hook available.
    func application(
        _ application: UIApplication,
        willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = LaneSignals.shared
        return true
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        FirebaseApp.configure()
        LaneReach.start()
        TrackAttribution.shared.bootstrap()
        LaneSignals.shared.bootstrapAtLaunch()
        LaneSignals.shared.onTokenRefresh = { Task { await LaneRouter.shared.handleTokenRefresh() } }

        // Cold launch via a notification tap: `UNUserNotificationCenterDelegate
        // .didReceive(response:)` is NOT guaranteed to fire for the exact tap
        // that launches the app from killed (a long-documented system quirk —
        // the native analogue of flutterfire's `getInitialMessage()` gap, see
        // `gray_flow_lessons.md`). `launchOptions` is the one source that's
        // always populated synchronously right here, so this is the only
        // reliable place to catch that specific tap.
        if let remoteNotification = launchOptions?[.remoteNotification] as? [AnyHashable: Any],
           let destination = LaneSignals.extractDestination(from: remoteNotification),
           LaneAllowlist.isAllowed(destination) {
            #if DEBUG
            NSLog("[lane.signals] cold launch via push, destination: %@", destination)
            #endif
            LaneStore.setPendingPushDestination(destination)
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        LaneSignals.shared.setApnsToken(deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        #if DEBUG
        print("[lane.signals] APNs registration failed: \(error)")
        #endif
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }

    /// Returning from the App Switcher (or Control Center / an interruption)
    /// occasionally leaves the window with a STALE, too-large bottom safe
    /// area — as if the home-indicator inset got double-counted — until
    /// something forces a fresh layout pass. Rotating the device to
    /// landscape and back "fixes" it because a rotation always forces UIKit
    /// to recompute safe area insets and re-layout the whole window from
    /// scratch. Repeated a few times over the first second after becoming
    /// active (not just once, immediately) — the stale value isn't always
    /// "in place" yet at the exact instant this fires, so one early pass can
    /// run before there's anything wrong to correct yet.
    func applicationDidBecomeActive(_ application: UIApplication) {
        for delayMs in [0, 120, 400, 900] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delayMs)) {
                Self.refreshSafeAreaLayout()
            }
        }
    }

    private static func refreshSafeAreaLayout() {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first?.windows.first(where: { $0.isKeyWindow })
        else { return }
        // Re-assigning a view's own frame is a well-known way to force UIKit
        // to fully re-run layout (and safe-area propagation) for the whole
        // window, independent of whatever specific state got stuck.
        window.frame = window.frame
        guard let root = window.rootViewController else { return }
        let original = root.additionalSafeAreaInsets
        root.additionalSafeAreaInsets = UIEdgeInsets(
            top: original.top, left: original.left, bottom: original.bottom + 0.5, right: original.right
        )
        root.view.setNeedsLayout()
        root.view.layoutIfNeeded()
        root.additionalSafeAreaInsets = original
        root.view.setNeedsLayout()
        root.view.layoutIfNeeded()
    }
}
