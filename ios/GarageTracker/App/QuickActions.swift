import UIKit

// Press and hold the app icon: Add fuel, Log service, Add document, Add a
// vehicle. The items are listed in Info.plist (so they show before the app
// is ever opened); each one's type is a garagetracker:// link, which the app
// opens like a widget tap.

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem { QuickActions.pending = URL(string: item.type) }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = QuickActionSceneDelegate.self
        return config
    }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard let url = URL(string: shortcutItem.type) else { return completionHandler(false) }
        QuickActions.pending = url
        completionHandler(true)
    }
}

enum QuickActions {
    /// Set when an icon menu item was picked; the app opens it once it's ready.
    nonisolated(unsafe) static var pending: URL? {
        didSet {
            if pending != nil { NotificationCenter.default.post(name: picked, object: nil) }
        }
    }

    static let picked = Notification.Name("QuickActionPicked")

    /// The link waiting to be opened, cleared as it's taken.
    static func take() -> URL? {
        defer { pending = nil }
        return pending
    }
}
