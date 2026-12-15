import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = AppController()
        AppTheme.apply(to: window)   // black or white design: interface style and tint of the whole app
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
