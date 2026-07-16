import AdSupport
import AppTrackingTransparency
import AppsFlyerLib
import Foundation

enum AdvertisingIdentifier {
    static func authorizationLabel() -> String {
        if #available(iOS 14, *) {
            switch ATTrackingManager.trackingAuthorizationStatus {
            case .authorized: return "authorized"
            case .denied: return "denied"
            case .restricted: return "restricted"
            case .notDetermined: return "notDetermined"
            @unknown default: return "unknown"
            }
        }
        return "authorized"
    }

    static func isAuthorized() -> Bool {
        if #available(iOS 14, *) {
            return ATTrackingManager.trackingAuthorizationStatus == .authorized
        }
        return ASIdentifierManager.shared().isAdvertisingTrackingEnabled
    }

    static func currentIDFA() -> String? {
        guard isAuthorized() else { return nil }

        let idfa = ASIdentifierManager.shared().advertisingIdentifier
        let zeroID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")
        guard idfa != zeroID else { return nil }
        return idfa.uuidString.uppercased()
    }

    static func valueForPayload() -> String {
        currentIDFA() ?? ""
    }

    static func applyToAppsFlyer() {
        guard let idfa = currentIDFA() else {
            return
        }

        var customData = AppsFlyerLib.shared().customData ?? [:]
        customData["advertising_id"] = idfa
        AppsFlyerLib.shared().customData = customData
    }

    static func testTrackingURL() -> URL? {
        guard let idfa = currentIDFA() else { return nil }
        return IntegrationConfig.testTrackingURL(withAdvertisingID: idfa)
    }

    static func logDiagnostics() {
        var lines: [String] = []
        lines.append("========== IDFA / advertising_id ==========")
        lines.append("att_status: \(authorizationLabel())")

        if let idfa = currentIDFA() {
            lines.append("advertising_id: \(idfa)")
            lines.append("status: ready for AppsFlyer test device + tracking link")
            if let url = IntegrationConfig.testTrackingURL(withAdvertisingID: idfa) {
                lines.append("test_tracking_url:")
                lines.append(url.absoluteString)
            }
            lines.append("next_steps:")
            lines.append("  1. Add this advertising_id to AppsFlyer Test Devices")
            lines.append("  2. Open test_tracking_url in Safari BEFORE install")
            lines.append("  3. Install app immediately after opening the link")
        } else {
            lines.append("advertising_id: MISS")
            lines.append("status: unavailable until user allows tracking (ATT)")
            lines.append("hint: Settings → Privacy → Tracking → allow CoopClimate")
        }

        lines.append("============================================")
        // print(lines.joined(separator: "\n"))
    }
}
