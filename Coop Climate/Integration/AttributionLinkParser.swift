import Foundation

enum AttributionLinkParser {
    private static let urlCarrierKeys = [
        "link",
        "af_dp",
        "clickURL",
        "click_url",
        "original_link",
        "af_web_dp"
    ]

    static func enrich(_ data: [String: Any]) -> [String: Any] {
        var enriched = data

        for key in urlCarrierKeys {
            mergeQueryItems(from: enriched[key], into: &enriched)
        }

        if let clickEvent = enriched["click_event"] as? [String: Any] {
            for (key, value) in clickEvent where enriched[key] == nil || isMissingOrEmpty(enriched[key]) {
                enriched[key] = value
            }
            for key in urlCarrierKeys {
                mergeQueryItems(from: clickEvent[key], into: &enriched)
            }
        }

        return enriched
    }

    private static func mergeQueryItems(from rawValue: Any?, into target: inout [String: Any]) {
        guard let urlString = stringify(rawValue), !urlString.isEmpty else { return }

        guard let components = URLComponents(string: urlString),
              let queryItems = components.queryItems else { return }

        for item in queryItems {
            let name = item.name
            guard !name.isEmpty else { continue }
            guard let value = item.value, !value.isEmpty else { continue }
            if target[name] == nil || isMissingOrEmpty(target[name]) || isOrganicPlaceholder(target[name]) {
                target[name] = value
            }
        }
    }

    static func isOrganicPlaceholder(_ value: Any?) -> Bool {
        guard let text = stringify(value)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return true
        }
        let lower = text.lowercased()
        return lower == "organic" || lower == "none" || lower == "null"
    }

    static func shouldPreferIncoming(existing: Any?, incoming: Any) -> Bool {
        if isMissingOrEmpty(existing) { return true }
        if isOrganicPlaceholder(existing), !isOrganicPlaceholder(incoming) { return true }
        return false
    }

    private static func stringify(_ value: Any?) -> String? {
        guard let value else { return nil }
        if value is NSNull { return nil }
        if let string = value as? String { return string }
        if let bool = value as? Bool { return bool ? "true" : "false" }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        let text = String(describing: value)
        return text.isEmpty ? nil : text
    }

    private static func isMissingOrEmpty(_ value: Any?) -> Bool {
        stringify(value)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }
}
