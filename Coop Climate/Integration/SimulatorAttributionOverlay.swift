import Foundation

enum SimulatorAttributionOverlay {
    static var isEnabled: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    static func apply(to body: [String: Any]) -> [String: Any] {
        guard isEnabled else { return body }

        var merged = IntegrationConfig.referenceAttributionPayload()

        for (key, value) in body where !isMissingOrEmpty(value) {
            merged[key] = value
        }

        return merged
    }

    private static func isMissingOrEmpty(_ value: Any) -> Bool {
        if value is NSNull { return true }
        if let string = value as? String {
            return string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return false
    }
}
