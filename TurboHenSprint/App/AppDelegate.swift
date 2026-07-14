import UIKit

/// Controls device orientation: portrait-only for the main game, all
/// orientations allowed only during the loading screen.
class AppDelegate: NSObject, UIApplicationDelegate {

    /// Set to `true` while the loading screen is visible so it can rotate.
    static var loadingScreenVisible = true

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppDelegate.loadingScreenVisible ? .all : .portrait
    }
}
