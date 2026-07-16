import Foundation
import AppsFlyerLib

enum ConfigPayloadMapper {
    static func applyMappedFields(to body: inout [String: Any]) {
        normalizeAttributionAliases(in: &body)
        promoteDeepLinkSubParams(in: &body)

        let afID = firstString(in: body, keys: ["af_id"]) ?? AppsFlyerLib.shared().getAppsFlyerUID()
        let afStatus = firstString(in: body, keys: ["af_status", "AFStatus", "status"]) ?? ""
        let mediaSource = firstString(in: body, keys: ["media_source", "pid"]) ?? ""
        let campaign = resolvedCampaign(in: body, afStatus: afStatus)
        let campaignID = firstString(in: body, keys: ["campaign_id", "af_c_id"]) ?? ""
        let agency = firstString(in: body, keys: ["agency", "af_prt"]) ?? ""
        let siteID = firstString(in: body, keys: ["siteid", "af_siteid", "af_site_id"]) ?? ""
        let adset = firstString(in: body, keys: ["adset", "adset_id"]) ?? ""
        let afAdset = firstString(in: body, keys: ["af_adset"]) ?? ""
        let isRetargeting = firstString(in: body, keys: ["is_retargeting"]) ?? ""
        let advertisingID = resolvedAdvertisingID(in: body)
        let storeID = IntegrationConfig.storeID

        body["sub_id_1"] = firstString(in: body, keys: ["deep_link_sub1"])
            ?? resolvedPrimaryStatus(afStatus: afStatus, mediaSource: mediaSource, campaign: campaign)
        body["sub_id_2"] = firstString(in: body, keys: ["deep_link_sub2", "media_source", "pid"]) ?? ""
        body["sub_id_3"] = firstString(in: body, keys: ["deep_link_sub3", "campaign", "c"]) ?? ""
        body["sub_id_4"] = firstString(in: body, keys: ["deep_link_sub4", "campaign_id", "af_c_id"]) ?? ""
        body["sub_id_5"] = storeID
        body["sub_id_6"] = siteID
        body["sub_id_7"] = agency
        body["sub_id_8"] = adset
        body["sub_id_9"] = afAdset
        body["sub_id_10"] = afID
        body["sub_id_11"] = mediaSource

        body["extra_param_1"] = isRetargeting
        body["extra_param_2"] = firstString(in: body, keys: ["af_sub1"]) ?? ""
        body["extra_param_3"] = firstString(in: body, keys: ["af_sub2"]) ?? ""
        body["extra_param_4"] = firstString(in: body, keys: ["af_sub3"]) ?? ""
        body["extra_param_5"] = firstString(in: body, keys: ["af_sub4"]) ?? ""
        body["extra_param_6"] = firstString(in: body, keys: ["af_sub5"]) ?? ""
        body["extra_param_7"] = buildExtraParam7(
            afID: afID,
            agency: agency,
            campaign: campaign,
            campaignID: campaignID,
            mediaSource: mediaSource,
            siteID: siteID,
            adset: adset,
            afAdset: afAdset,
            isRetargeting: isRetargeting,
            advertisingID: advertisingID
        )
        body["extra_param_8"] = resolvedExtraParam8(
            afStatus: afStatus,
            mediaSource: mediaSource,
            campaign: campaign
        )
        body["deep_link_value"] = firstString(in: body, keys: ["deep_link_value"]) ?? ""
        body["advertising_id"] = advertisingID
    }

    /// Как в FeatherRoute-клиенте + fallback как на их config.php (экран «Передача параметров»).
    /// Клиент FeatherRoute при `Non-organic` оставляет поле пустым — URL дописывает сервер (campaign / Organic).
    /// У coopcliimate.com сервер этого не делает, поэтому дозаполняем здесь.
    private static func resolvedExtraParam8(afStatus: String, mediaSource: String, campaign: String) -> String {
        if !afStatus.isEmpty,
           !AttributionLinkParser.isOrganicPlaceholder(afStatus),
           afStatus.lowercased() != "non-organic" {
            return afStatus
        }

        // Non-organic → FeatherRoute server кладёт campaign в extra_param_8
        if !campaign.isEmpty, !AttributionLinkParser.isOrganicPlaceholder(campaign) {
            return campaign
        }

        // Organic / пустой Non-organic → показываем статус, как в URL FeatherRoute
        if !afStatus.isEmpty {
            return afStatus
        }

        if !mediaSource.isEmpty, !AttributionLinkParser.isOrganicPlaceholder(mediaSource) {
            return mediaSource
        }

        return ""
    }

    private static func resolvedCampaign(in body: [String: Any], afStatus: String) -> String {
        if let campaign = firstString(in: body, keys: ["campaign", "c"]) {
            return campaign
        }
        if AttributionLinkParser.isOrganicPlaceholder(afStatus) {
            return ""
        }
        return afStatus
    }

    private static func resolvedPrimaryStatus(afStatus: String, mediaSource: String, campaign: String) -> String {
        if !afStatus.isEmpty, !AttributionLinkParser.isOrganicPlaceholder(afStatus) {
            return afStatus
        }
        if !mediaSource.isEmpty, !AttributionLinkParser.isOrganicPlaceholder(mediaSource) {
            return "Non-organic"
        }
        if !campaign.isEmpty, !AttributionLinkParser.isOrganicPlaceholder(campaign) {
            return "Non-organic"
        }
        return afStatus.isEmpty ? campaign : afStatus
    }

    private static func promoteDeepLinkSubParams(in body: inout [String: Any]) {
        for index in 1...5 {
            let deepLinkKey = "deep_link_sub\(index)"
            let afSubKey = "af_sub\(index)"
            if isMissingOrEmpty(body[afSubKey]), let value = firstString(in: body, keys: [deepLinkKey]) {
                body[afSubKey] = value
            }
        }
    }

    private static func normalizeAttributionAliases(in body: inout [String: Any]) {
        promoteAlias(in: &body, canonical: "siteid", aliases: ["af_siteid", "af_site_id"])
        promoteAlias(in: &body, canonical: "adset", aliases: ["adset_id"])
        promoteAlias(in: &body, canonical: "af_adset", aliases: [])
        promoteAlias(in: &body, canonical: "is_retargeting", aliases: ["is_retargeting"])
        promoteAlias(in: &body, canonical: "pid", aliases: ["media_source"])
        promoteAlias(in: &body, canonical: "c", aliases: ["campaign"])
        promoteAlias(in: &body, canonical: "af_c_id", aliases: ["campaign_id"])
        promoteAlias(in: &body, canonical: "media_source", aliases: ["pid"])
        promoteAlias(in: &body, canonical: "campaign", aliases: ["c"])
        promoteAlias(in: &body, canonical: "campaign_id", aliases: ["af_c_id"])
        promoteAlias(in: &body, canonical: "agency", aliases: ["af_prt"])
    }

    private static func promoteAlias(in body: inout [String: Any], canonical: String, aliases: [String]) {
        if !isMissingOrEmpty(body[canonical]), !AttributionLinkParser.isOrganicPlaceholder(body[canonical]) { return }
        for alias in aliases {
            if let value = firstString(in: body, keys: [alias]) {
                body[canonical] = value
                return
            }
        }
    }

    private static func resolvedAdvertisingID(in body: [String: Any]) -> String {
        if let fromBody = firstString(in: body, keys: ["advertising_id", "idfa", "IDFA"]), !fromBody.isEmpty {
            return fromBody.uppercased()
        }
        return AdvertisingIdentifier.valueForPayload()
    }

    private static func buildExtraParam7(
        afID: String,
        agency: String,
        campaign: String,
        campaignID: String,
        mediaSource: String,
        siteID: String,
        adset: String,
        afAdset: String,
        isRetargeting: String,
        advertisingID: String
    ) -> String {
        [
            "af_id=\(afID)",
            "agency=\(agency)",
            "campaign=\(campaign)",
            "campaign_id=\(campaignID)",
            "media_source=\(mediaSource)",
            "siteid=\(siteID)",
            "adset=\(adset)",
            "af_adset=\(afAdset)",
            "is_retargeting=\(isRetargeting)",
            "advertising_id=\(advertisingID)"
        ].joined(separator: "&")
    }

    private static func firstString(in body: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = body[key], let string = stringify(value), !string.isEmpty {
                return string
            }
        }
        return nil
    }

    private static func stringify(_ value: Any) -> String? {
        if value is NSNull { return nil }
        if let string = value as? String { return string }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if let bool = value as? Bool { return bool ? "true" : "false" }
        let text = String(describing: value)
        return text.isEmpty ? nil : text
    }

    private static func isMissingOrEmpty(_ value: Any?) -> Bool {
        guard let value else { return true }
        if value is NSNull { return true }
        if let string = value as? String {
            return string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return false
    }
}
