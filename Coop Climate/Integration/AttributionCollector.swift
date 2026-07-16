import Foundation
import AppsFlyerLib
import UIKit

enum AppsFlyerLauncher {
    static func startIfATTCompleted(source: String) {
        guard TrackingAuthorizationGate.isCompleted else {
            return
        }
        tryStart(source: source)
    }

    static func start(source: String) {
        tryStart(source: source)
    }

    private static func tryStart(source: String) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { tryStart(source: source) }
            return
        }

        guard UIApplication.shared.applicationState == .active else {
            return
        }

        let uid = AppsFlyerLib.shared().getAppsFlyerUID()
        AdvertisingIdentifier.applyToAppsFlyer()
        AppsFlyerLib.shared().start()
    }
}

final class AttributionCollector: NSObject {
    static let shared = AttributionCollector()

    private(set) var conversionData: [String: Any] = [:]
    private(set) var deepLinkData: [String: Any] = [:]
    private(set) var isReady = false

    private var conversionReady = false
    private var deepLinkPhaseComplete = false
    private var hasConversionSignal = false
    private var didConversionDelegateWork = false

    private var readyHandlers: [() -> Void] = []
    private var didScheduleFallback = false
    private var didScheduleOrganicRetry = false
    private var didScheduleDeepLinkWait = false
    private var organicRetryCount = 0
    private var didPrintConversionStatus = false

    private let maxOrganicRetries = 3
    private let organicRetryDelay: TimeInterval = 2
    private let retryResponseTimeout: TimeInterval = 4
    private let fallbackTimeout: TimeInterval = 10
    private let deepLinkWaitTimeout: TimeInterval = 5
    private let organicDeepLinkWaitTimeout: TimeInterval = 8

    private override init() {
        super.init()
        #if targetEnvironment(simulator)
        scheduleSimulatorBootstrap()
        #endif
    }

    func whenReady(handler: @escaping () -> Void) {
        if conversionReady && deepLinkPhaseComplete {
            DispatchQueue.main.async(execute: handler)
            return
        }

        readyHandlers.append(handler)
        scheduleFallbackIfNeeded()
    }

    func forceReady() {
        guard !(conversionReady && deepLinkPhaseComplete) else { return }
        markConversionDelegateNotWorked(reason: "forceReady")
        hasConversionSignal = true
        completeDeepLinkPhase(reason: "forceReady")
        markConversionReady()
    }

    func mergedAttributionPayload() -> [String: Any] {
        var merged = conversionData
        for (key, value) in deepLinkData {
            if AttributionLinkParser.shouldPreferIncoming(existing: merged[key], incoming: value) {
                merged[key] = value
            }
        }
        merged = AttributionLinkParser.enrich(merged)
        merged = SimulatorAttributionOverlay.apply(to: merged)
        return merged
    }

    func ingestConversionData(_ data: [AnyHashable: Any], source: String) {
        let normalized = AttributionLinkParser.enrich(Self.normalize(data))
        Self.logDictionary(normalized, label: "conversion-\(source)")
        mergeConversionData(normalized)
        hasConversionSignal = true
        evaluateReadiness()
    }

    func ingestConversionFailure() {
        markConversionDelegateNotWorked(reason: "onConversionDataFail")
        hasConversionSignal = true
        evaluateReadiness(force: true)
    }

    func ingestDeepLinkData(_ data: [AnyHashable: Any]) {
        let normalized = AttributionLinkParser.enrich(Self.normalize(data))
        Self.logDictionary(normalized, label: "deeplink")
        for (key, value) in normalized {
            if AttributionLinkParser.shouldPreferIncoming(existing: deepLinkData[key], incoming: value) {
                deepLinkData[key] = value
            }
        }
        if hasConversionSignal, !conversionReady, isOrganicAttribution(conversionData) {
            markConversionReady()
        }
        completeDeepLinkPhase(reason: "deeplink-data")
    }

    private func mergeConversionData(_ data: [String: Any]) {
        for (key, value) in data {
            conversionData[key] = value
        }
    }

    private func evaluateReadiness(force: Bool = false) {
        guard !conversionReady else {
            return
        }

        if !force, shouldRetryForOrganic() {
            scheduleOrganicRetryIfNeeded()
            scheduleDeepLinkWaitIfNeeded(timeout: organicDeepLinkWaitTimeout)
            return
        }

        if !force, isOrganicAttribution(conversionData), !deepLinkPhaseComplete {
            scheduleDeepLinkWaitIfNeeded(timeout: organicDeepLinkWaitTimeout)
            return
        }

        markConversionReady()
    }

    private func markConversionReady() {
        guard !conversionReady else { return }
        conversionReady = true
        isReady = true

        printConversionDelegateFinalStatus()

        Self.logDictionary(mergedAttributionPayload(), label: "merged-attribution")

        scheduleDeepLinkWaitIfNeeded(timeout: deepLinkWaitTimeout)
        tryFireReadyHandlers()
    }

    private func completeDeepLinkPhase(reason: String) {
        guard !deepLinkPhaseComplete else { return }
        deepLinkPhaseComplete = true

        if hasConversionSignal, !conversionReady {
            markConversionReady()
            return
        }

        tryFireReadyHandlers()
    }

    private func scheduleDeepLinkWaitIfNeeded(timeout: TimeInterval? = nil) {
        guard !didScheduleDeepLinkWait else { return }
        didScheduleDeepLinkWait = true

        let delay = timeout ?? deepLinkWaitTimeout
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.completeDeepLinkPhase(reason: "deeplink-timeout")
        }
    }

    private func tryFireReadyHandlers() {
        guard conversionReady && deepLinkPhaseComplete else { return }

        let handlers = readyHandlers
        readyHandlers.removeAll()
        handlers.forEach { $0() }
    }

    #if targetEnvironment(simulator)
    private func scheduleSimulatorBootstrap() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.bootstrapSimulatorIfNeeded()
        }
    }

    private func bootstrapSimulatorIfNeeded() {
        guard !conversionReady else { return }
        mergeConversionData(IntegrationConfig.referenceAttributionPayload())
        hasConversionSignal = true
        completeDeepLinkPhase(reason: "simulator-bootstrap")
        markConversionReady()
    }
    #endif

    private func shouldRetryForOrganic() -> Bool {
        organicRetryCount < maxOrganicRetries && isOrganicAttribution(conversionData)
    }

    private func isOrganicAttribution(_ data: [String: Any]) -> Bool {
        let candidateKeys = ["af_status", "AFStatus", "media_source", "pid", "status"]
        for key in candidateKeys {
            guard let raw = data[key] else { continue }
            let value = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if value == "organic" || value.contains("organic") {
                return true
            }
        }

        return !hasNonOrganicAttribution(in: data) && !hasNonOrganicAttribution(in: deepLinkData)
    }

    private func hasNonOrganicAttribution(in data: [String: Any]) -> Bool {
        let keys = ["media_source", "pid", "campaign", "c", "af_sub1", "deep_link_sub1"]
        for key in keys {
            guard let raw = data[key] else { continue }
            let value = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty, !AttributionLinkParser.isOrganicPlaceholder(value) {
                return true
            }
        }
        return false
    }

    private func scheduleOrganicRetryIfNeeded() {
        guard !didScheduleOrganicRetry else { return }
        didScheduleOrganicRetry = true
        organicRetryCount += 1

        DispatchQueue.main.asyncAfter(deadline: .now() + organicRetryDelay) {
            AppsFlyerLauncher.start(source: "organic-retry")
        }

        scheduleFallback(after: organicRetryDelay + retryResponseTimeout)
    }

    private func scheduleFallbackIfNeeded() {
        guard !didScheduleFallback else { return }
        didScheduleFallback = true
        scheduleFallback(after: fallbackTimeout)
    }

    private func scheduleFallback(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.conversionReady else { return }
            self.markConversionDelegateNotWorked(reason: "timeout")
            self.hasConversionSignal = true
            self.markConversionReady()
        }
    }

    private func markConversionDelegateWorked(_ conversionInfo: [AnyHashable: Any]) {
        didConversionDelegateWork = true
        Self.logDropOnConversionDataSuccess(conversionInfo)
    }

    private func markConversionDelegateNotWorked(reason: String) {
        guard !didConversionDelegateWork else { return }
        Self.logDropOnConversionDataNotWorked(reason: reason)
    }

    private func printConversionDelegateFinalStatus() {
        guard !didPrintConversionStatus else { return }
        didPrintConversionStatus = true

        if didConversionDelegateWork {
        } else {
        }
    }

    private static func isMissingOrEmpty(_ value: Any?) -> Bool {
        guard let value else { return true }
        if value is NSNull { return true }
        if let string = value as? String {
            return string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return false
    }

    private static func logDictionary(_ dictionary: [AnyHashable: Any], label: String) {
        let normalized = normalize(dictionary)
        guard let data = try? JSONSerialization.data(withJSONObject: normalized, options: [.prettyPrinted, .sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
    }

    private static func normalize(_ data: [AnyHashable: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in data {
            guard let stringKey = key as? String else { continue }
            result[stringKey] = jsonValue(value)
        }
        return result
    }

    private static func jsonValue(_ value: Any) -> Any {
        if value is NSNull { return NSNull() }
        if let string = value as? String { return string }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue
            }
            return number
        }
        if let bool = value as? Bool { return bool }
        if let dict = value as? [AnyHashable: Any] {
            return normalize(dict)
        }
        if let array = value as? [Any] {
            return array.map { jsonValue($0) }
        }
        return String(describing: value)
    }

    private static func display(_ value: Any) -> String {
        if value is NSNull { return "" }
        if let string = value as? String { return string }
        return String(describing: value)
    }

    private static func logDropOnConversionDataSuccess(_ conversionInfo: [AnyHashable: Any]) {
        let normalized = normalize(conversionInfo)
        let sortedKeys = normalized.keys.sorted()

        var lines: [String] = []
        lines.append("========== DROP onConversionDataSuccess ==========")
        lines.append("DROP onConversionDataSuccess: worked")
        lines.append("bundle_id: \(IntegrationConfig.bundleID)")
        lines.append("store_id: \(IntegrationConfig.storeID)")
        lines.append("method: onConversionDataSuccess")
        lines.append("af_uid: \(AppsFlyerLib.shared().getAppsFlyerUID())")
        lines.append("total keys: \(sortedKeys.count)")
        lines.append("")

        let highlightKeys = [
            "af_status",
            "media_source",
            "campaign",
            "campaign_id",
            "is_first_launch",
            "install_time",
            "link"
        ]

        lines.append("[main attribution fields]")
        for key in highlightKeys {
            if let value = normalized[key] {
                lines.append("  OK  \(key) = \(display(value))")
            } else {
                lines.append("  —   \(key)")
            }
        }
        lines.append("")

        lines.append("[all conversion keys]")
        if sortedKeys.isEmpty {
            lines.append("  MISS no keys in conversionInfo")
        } else {
            for key in sortedKeys {
                lines.append("  OK  \(key) = \(display(normalized[key]!))")
            }
        }

        lines.append("==================================================")
        // print(lines.joined(separator: "\n"))
    }

    private static func logDropOnConversionDataNotWorked(reason: String) {
        var lines: [String] = []
        lines.append("========== DROP onConversionDataSuccess ==========")
        lines.append("DROP onConversionDataSuccess: notworked")
        lines.append("bundle_id: \(IntegrationConfig.bundleID)")
        lines.append("store_id: \(IntegrationConfig.storeID)")
        lines.append("reason: \(reason)")
        lines.append("method: onConversionDataSuccess was NOT called")
        lines.append("==================================================")
        // print(lines.joined(separator: "\n"))
    }

    private static func logDropOnConversionDataFail(_ error: Error) {
        var lines: [String] = []
        lines.append("========== DROP onConversionDataFail ==========")
        lines.append("DROP onConversionDataSuccess: notworked")
        lines.append("bundle_id: \(IntegrationConfig.bundleID)")
        lines.append("method: onConversionDataFail")
        lines.append("error: \(error.localizedDescription)")
        lines.append("===============================================")
        // print(lines.joined(separator: "\n"))
    }
}

extension AttributionCollector: AppsFlyerLibDelegate {
    @objc func onConversionDataSuccess(_ conversionInfo: [AnyHashable: Any]) {
        markConversionDelegateWorked(conversionInfo)
        ingestConversionData(conversionInfo, source: "delegate")
    }

    @objc func onConversionDataFail(_ error: Error) {
        Self.logDropOnConversionDataFail(error)
        ingestConversionFailure()
    }
}

extension AttributionCollector: AppsFlyerDeepLinkDelegate {
    func didResolveDeepLink(_ result: DeepLinkResult) {
        if result.status == .found, let deepLink = result.deepLink {
            var payload = deepLink.clickEvent ?? [:]
            if let value = deepLink.deeplinkValue, !value.isEmpty {
                payload["deep_link_value"] = value
            }
            ingestDeepLinkData(payload)
        } else {
            completeDeepLinkPhase(reason: "status-\(result.status)")
        }
    }
}
