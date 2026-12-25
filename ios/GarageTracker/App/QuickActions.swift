import CloudKit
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
        if let share = options.cloudKitShareMetadata { CloudInvites.arrived(share) }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = QuickActionSceneDelegate.self
        return config
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // iCloud tells the app when the family changes, so alerts arrive quickly.
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        NotificationCenter.default.post(name: CloudInvites.familyChanged, object: nil)
        // Give the app a moment to fetch and show any alert.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { completionHandler(.newData) }
    }
}

/// iCloud invite links and "the family changed" pings.
enum CloudInvites {
    static let accepted = Notification.Name("CloudInviteAccepted")
    static let familyChanged = Notification.Name("CloudFamilyChanged")
    nonisolated(unsafe) static var pending: CKShare.Metadata?

    static func arrived(_ metadata: CKShare.Metadata) {
        pending = metadata
        NotificationCenter.default.post(name: accepted, object: nil)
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

    /// Someone tapped an iCloud invite to join a group.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        CloudInvites.arrived(metadata)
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
