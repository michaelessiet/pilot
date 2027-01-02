// The app Xcode's UI tests need beside them. The tests drive Pilot Trial, by its bundle id; this one holds a
// plain UIKit text view, to see what the system's keyboard does where nothing of uni's is in between.
import UIKit

@main
final class HostApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        let c = UIViewController()
        let text = UITextView(frame: w.bounds.insetBy(dx: 16, dy: 80))
        text.font = .systemFont(ofSize: 17)
        text.accessibilityIdentifier = "plain"
        c.view.backgroundColor = .systemBackground
        c.view.addSubview(text)
        w.rootViewController = c
        w.makeKeyAndVisible()
        window = w
        return true
    }
}
