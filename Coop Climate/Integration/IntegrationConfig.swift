import Foundation

enum IntegrationConfig {
    static let appsFlyerDevKey = "V2kkxWC5k2zHhFqucPTLEm"
    static let appsFlyerAppleAppID = "6778782108"
    static let configURL = URL(string: "https://coopcliimate.com/config.php")!
    static let bundleID = "com.climatewheather.CoopClimate"
    static let firebaseProjectID = "57312710778"

    static var storeID: String {
        let trimmed = appsFlyerAppleAppID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return bundleID }
        return trimmed.hasPrefix("id") ? trimmed : "id\(trimmed)"
    }

    private static let testTrackingQuery =
        "pid=Test%20Source" +
        "&c=testsub_testsub2_testsub_testsub_testsub_testsub_testsub_testsub1%20%23extra" +
        "&siteid=syndicate_g" +
        "&adset=testsub" +
        "&af_adset=testsub3" +
        "&af_c_id=testsub4" +
        "&agency=Test%20Agency" +
        "&af_sub1=testextra2" +
        "&af_sub2=testextra3" +
        "&af_sub3=testextra4" +
        "&af_sub4=testextra5" +
        "&af_sub5=testextra6" +
        "&is_retargeting=true" +
        "&deep_link_value=deep_link_test" +
        "&deep_link_sub1=testsub1" +
        "&deep_link_sub2=testsub2" +
        "&deep_link_sub3=testsub3" +
        "&deep_link_sub4=testsub4"

    static func testTrackingURL(withAdvertisingID idfa: String) -> URL? {
        let encodedIDFA = idfa.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? idfa
        let urlString = "https://app.appsflyer.com/id\(appsFlyerAppleAppID)?\(testTrackingQuery)&advertising_id=\(encodedIDFA)"
        return URL(string: urlString)
    }

    static func referenceAttributionPayload() -> [String: Any] {
        [
            "pid": "Test Source",
            "media_source": "Test Source",
            "campaign": "testsub_testsub2_testsub_testsub_testsub_testsub_testsub_testsub1 #extra",
            "c": "testsub_testsub2_testsub_testsub_testsub_testsub_testsub_testsub1 #extra",
            "siteid": "syndicate_g",
            "adset": "testsub",
            "af_adset": "testsub3",
            "af_c_id": "testsub4",
            "campaign_id": "testsub4",
            "agency": "Test Agency",
            "af_sub1": "testextra2",
            "af_sub2": "testextra3",
            "af_sub3": "testextra4",
            "af_sub4": "testextra5",
            "af_sub5": "testextra6",
            "is_retargeting": "true",
            "deep_link_value": "deep_link_test",
            "deep_link_sub1": "testsub1",
            "deep_link_sub2": "testsub2",
            "deep_link_sub3": "testsub3",
            "deep_link_sub4": "testsub4",
            "af_status": "Non-organic",
            "link": "https://app.appsflyer.com/id\(appsFlyerAppleAppID)?\(testTrackingQuery)"
        ]
    }
}
