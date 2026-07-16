import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging
import AppsFlyerLib

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        FirebaseApp.configure()

        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self

        configureAppsFlyer()
        registerForRemoteNotificationsIfAlreadyAuthorized(for: application)
        
        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        TrackingAuthorizationGate.notifyAppBecameActive()
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let tokenHex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Messaging.messaging().apnsToken = deviceToken
        AppsFlyerLib.shared().registerUninstall(deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
    }

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        AppsFlyerLib.shared().handleOpen(url, options: options)
        return true
    }

    func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool {
        AppsFlyerLib.shared().continue(userActivity, restorationHandler: nil)
        return true
    }

    private func configureAppsFlyer() {
        let appsFlyer = AppsFlyerLib.shared()
        appsFlyer.setValue(IntegrationConfig.appsFlyerDevKey, forKey: "appsFlyerDevKey")
        appsFlyer.setValue(IntegrationConfig.appsFlyerAppleAppID, forKey: "appleAppID")
        appsFlyer.delegate = AttributionCollector.shared
        appsFlyer.deepLinkDelegate = AttributionCollector.shared
        appsFlyer.waitForATTUserAuthorization(timeoutInterval: 60)

//        #if DEBUG
//        appsFlyer.isDebug = true
//        #endif

//        print("[AppsFlyer] configured devKey=\(IntegrationConfig.appsFlyerDevKey) appID=\(IntegrationConfig.appsFlyerAppleAppID)")
//        print("[AppsFlyer] delegate=AttributionCollector — waiting for ATT before start()")
    }

    private func registerForRemoteNotificationsIfAlreadyAuthorized(for application: UIApplication) {
//        #if targetEnvironment(simulator)
//        print("[Push] skip APNs registration on simulator")
//        return
//        #endif

        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            DispatchQueue.main.async {
                application.registerForRemoteNotifications()
            }
        }
    }
}

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else {
            return
        }
        NotificationCenter.default.post(
            name: .fcmTokenDidUpdate,
            object: nil,
            userInfo: ["token": token]
        )
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .sound, .badge])
        } else {
            completionHandler([.alert, .sound, .badge])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }

        let userInfo = response.notification.request.content.userInfo

        guard let url = PushURLExtractor.extractURL(from: userInfo) else {
            return
        }

        // Одноразовый URL: в WebView через siteWake, плюс сигнал в launch-flow если WebView ещё закрыт.
        WebRouteStorage.persistPushURL(url)
        NotificationCenter.default.post(name: AppEvents.openWebFromPush, object: nil, userInfo: ["url": url])
    }
}

extension Notification.Name {
    static let fcmTokenDidUpdate = Notification.Name("fcmTokenDidUpdate")
}

private enum PushURLExtractor {
    static func extractURL(from userInfo: [AnyHashable: Any]) -> URL? {
        if let urlString = userInfo["url"] as? String, let url = URL(string: urlString), !urlString.isEmpty { return url }

        if let data = userInfo["data"] as? [String: Any],
           let urlString = data["url"] as? String,
           let url = URL(string: urlString),
           !urlString.isEmpty {
            return url
        }

        if let aps = userInfo["aps"] as? [String: Any],
           let data = aps["data"] as? [String: Any],
           let urlString = data["url"] as? String,
           let url = URL(string: urlString),
           !urlString.isEmpty {
            return url
        }

        return nil
    }
}
