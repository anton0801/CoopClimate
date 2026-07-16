import AppTrackingTransparency
import UIKit

enum TrackingAuthorizationGate {
    private(set) static var isCompleted = false

    private static var didFinish = false
    private static var didAttemptRequest = false
    private static var pendingHandlers: [() -> Void] = []
    private static var didScheduleSafetyTimeout = false

    static func begin(completion: @escaping () -> Void) {
        if didFinish {
            DispatchQueue.main.async(execute: completion)
            return
        }

        pendingHandlers.append(completion)
        scheduleSafetyTimeoutIfNeeded()
        scheduleRequest()
    }

    static func notifyAppBecameActive() {
        scheduleRequest()
        AppsFlyerLauncher.startIfATTCompleted(source: "didBecomeActive")
    }

    static func forceFinishIfNeeded() {
        guard !didFinish else { return }
        finish()
    }

    private static func scheduleRequest() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            requestIfNeeded(retryCount: 0)
        }
    }

    private static func requestIfNeeded(retryCount: Int) {
        guard !didFinish else { return }

        guard UIApplication.shared.applicationState == .active else {
            guard retryCount < 20 else {
                finish()
                return
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                requestIfNeeded(retryCount: retryCount + 1)
            }
            return
        }

        if #available(iOS 14, *) {
            let status = ATTrackingManager.trackingAuthorizationStatus

            switch status {
            case .notDetermined:
                guard !didAttemptRequest else { return }
                didAttemptRequest = true

                ATTrackingManager.requestTrackingAuthorization { newStatus in
                    DispatchQueue.main.async {
                        finish()
                    }
                }
            case .restricted:
                finish()
            case .denied, .authorized:
                finish()
            @unknown default:
                finish()
            }
        } else {
            finish()
        }
    }

    private static func scheduleSafetyTimeoutIfNeeded() {
        guard !didScheduleSafetyTimeout else { return }
        didScheduleSafetyTimeout = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            guard !didFinish else { return }
            finish()
        }
    }

    private static func finish() {
        guard !didFinish else { return }
        didFinish = true
        isCompleted = true

        AdvertisingIdentifier.logDiagnostics()
        AdvertisingIdentifier.applyToAppsFlyer()
        AppsFlyerLauncher.startIfATTCompleted(source: "att-gate")

        let handlers = pendingHandlers
        pendingHandlers.removeAll()
        handlers.forEach { $0() }
    }
}

@available(iOS 14, *)
private extension ATTrackingManager.AuthorizationStatus {
    var logLabel: String {
        switch self {
        case .notDetermined: return "notDetermined"
        case .restricted: return "restricted"
        case .denied: return "denied"
        case .authorized: return "authorized"
        @unknown default: return "unknown"
        }
    }
}
