import Foundation
import SwiftUI
import UIKit
import UserNotifications

#if canImport(AppsFlyerLib)
import AppsFlyerLib
#endif

#if canImport(FirebaseMessaging)
import FirebaseMessaging
#endif

@MainActor
final class LaunchFlowModel: ObservableObject {
    enum Mode: String {
        case web
        case stub
        case unknown
    }

    enum State: Equatable {
        case loading
        case noInternetFirstRun
        case stub
        case notificationPrePrompt(url: URL)
        case web(url: URL)
    }

    @AppStorage("launch_mode") private var storedModeRaw: String = Mode.unknown.rawValue
    @AppStorage("last_web_url") private var lastWebUrlString: String = ""
    @AppStorage("last_web_expires") private var lastWebExpires: Double = 0
    @AppStorage("notif_prompt_last_skip") private var notifPromptLastSkip: Double = 0
    @AppStorage("config_flow_version") private var configFlowVersion: Int = 0

    @Published private(set) var state: State = .loading
    @Published private(set) var loadingMessage: String = "Loading…"

    private var hasStarted = false
    private var offlineRetryStarted = false
    private var pushObserver: NSObjectProtocol?

    private let configEndpoint = IntegrationConfig.configURL
    private let configRequestTimeout: TimeInterval = 15
    private let currentConfigFlowVersion = 4

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        recoverFromBrokenConfigLockIfNeeded()
        startObservingPushDeepLinks()
        Task { await start() }
    }

    /// Однократный сброс: раньше POST 404 ошибочно блокировал install как stub / offline.
    private func recoverFromBrokenConfigLockIfNeeded() {
        guard configFlowVersion < currentConfigFlowVersion else { return }
        storedModeRaw = Mode.unknown.rawValue
        lastWebUrlString = ""
        lastWebExpires = 0
        configFlowVersion = currentConfigFlowVersion
    }

    func retry() {
        NetworkMonitor.shared.setConnectivityRestoredHandler(nil)
        state = .loading
        hasStarted = false
        offlineRetryStarted = false
        startIfNeeded()
    }

    func startOfflineRetryIfNeeded() {
        guard !offlineRetryStarted else { return }
        offlineRetryStarted = true

        NetworkMonitor.shared.setConnectivityRestoredHandler { [weak self] in
            guard let self, self.state == .noInternetFirstRun else { return }
            self.retry()
        }
    }

    private func start() async {
        loadingMessage = "Loading…"

        let mode = Mode(rawValue: storedModeRaw) ?? .unknown
        switch mode {
        case .stub:
            state = .stub
            return
        case .web, .unknown:
            await startWebFlow(isFirstRun: mode == .unknown)
        }
    }

    private func startWebFlow(isFirstRun: Bool) async {
        loadingMessage = "Checking…"

        // Как в FeatherRoute: сначала ATT + AppsFlyer, потом NetworkMonitor.whenReady.
        await waitForAttributionPipeline()
        await waitForNetworkMonitorReady()

        let savedUrl = URL(string: lastWebUrlString)
        let savedExpires = Date(timeIntervalSince1970: lastWebExpires)
        let savedUrlIsFresh = (savedUrl != nil) && (savedExpires.timeIntervalSince1970 > 0) && (savedExpires > Date())

        // Повторный запуск с валидным кэшем — открываем WebView без POST (FeatherRoute).
        if !isFirstRun, savedUrlIsFresh, let url = savedUrl {
            guard NetworkMonitor.shared.isConnected else {
                state = .noInternetFirstRun
                return
            }
            await openWebWithNotificationGate(url: url)
            return
        }

        guard NetworkMonitor.shared.isConnected else {
            state = .noInternetFirstRun
            return
        }

        do {
            let result = try await ConfigService(endpoint: configEndpoint).fetchConfig(
                timeout: configRequestTimeout
            )

            if result.ok, let url = result.url {
                let expires = result.expires ?? Date().addingTimeInterval(7 * 24 * 60 * 60)
                storedModeRaw = Mode.web.rawValue
                lastWebUrlString = url.absoluteString
                lastWebExpires = expires.timeIntervalSince1970
                await openWebWithNotificationGate(url: url)
                return
            }

            storedModeRaw = Mode.stub.rawValue
            state = .stub
        } catch {

            if ConfigFetchError.isConnectivityFailure(error) || !NetworkMonitor.shared.isConnected {
                if !isFirstRun, let url = savedUrl {
                    storedModeRaw = Mode.web.rawValue
                    await openWebWithNotificationGate(url: url)
                    return
                }
                state = .noInternetFirstRun
                return
            }

            if !isFirstRun, let url = savedUrl {
                storedModeRaw = Mode.web.rawValue
                await openWebWithNotificationGate(url: url)
                return
            }

            // Как в FeatherRoute: ошибка сервера/декод — native app, НЕ «нет интернета».
            storedModeRaw = Mode.stub.rawValue
            state = .stub
        }
    }

    private func waitForAttributionPipeline() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            TrackingAuthorizationGate.begin {
                AttributionCollector.shared.whenReady {
                    continuation.resume()
                }
            }
        }
    }

    private func waitForNetworkMonitorReady() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            NetworkMonitor.shared.whenReady {
                continuation.resume()
            }
        }
    }

    private func openWebWithNotificationGate(url: URL) async {
        WebRouteStorage.persist(url)
        let shouldShow = await shouldShowNotificationPrePrompt()
        if shouldShow {
            state = .notificationPrePrompt(url: url)
        } else {
            state = .web(url: url)
        }
    }

    private func shouldShowNotificationPrePrompt() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if settings.authorizationStatus != .notDetermined {
            return false
        }

        let lastSkipDate = Date(timeIntervalSince1970: notifPromptLastSkip)
        if notifPromptLastSkip > 0, Date().timeIntervalSince(lastSkipDate) < 3 * 24 * 60 * 60 {
            return false
        }

        return true
    }

    func requestNotificationsThenOpenWeb(url: URL) {
        Task {
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
            await MainActor.run {
                UIApplication.shared.registerForRemoteNotifications()
            }
            state = .web(url: url)
        }
    }

    func skipNotificationsThenOpenWeb(url: URL) {
        notifPromptLastSkip = Date().timeIntervalSince1970
        state = .web(url: url)
    }
}

private extension LaunchFlowModel {
    func startObservingPushDeepLinks() {
        guard pushObserver == nil else { return }
        pushObserver = NotificationCenter.default.addObserver(
            forName: AppEvents.openWebFromPush,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            guard let url = note.userInfo?["url"] as? URL else { return }
            // Одноразовый URL из push — не сохраняем как основную route-ссылку.
            self.state = .web(url: url)
        }
    }
}

enum AppEvents {
    static let openWebFromPush = Notification.Name("open_web_from_push")
}

private struct ConfigResponse: Decodable {
    let ok: Bool?
    let message: String?
    let url: String?
    let expires: FlexibleExpires?

    var isOK: Bool { ok == true }
    var urlValue: URL? {
        guard let url, !url.isEmpty else { return nil }
        return URL(string: url)
    }

    var expiresValue: Date? {
        guard let expires else { return nil }
        return expires.date
    }
}

private struct FlexibleExpires: Decodable {
    let date: Date

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Double.self) {
            date = Date(timeIntervalSince1970: value)
            return
        }
        if let value = try? container.decode(Int.self) {
            date = Date(timeIntervalSince1970: TimeInterval(value))
            return
        }
        if let value = try? container.decode(String.self), let double = Double(value) {
            date = Date(timeIntervalSince1970: double)
            return
        }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported expires format")
    }
}

private struct NormalizedConfigResponse {
    let ok: Bool
    let message: String?
    let url: URL?
    let expires: Date?
}

private enum ConfigFetchError: LocalizedError {
    case httpStatus(Int, body: String?)
    case invalidResponse
    case decodeFailed(String)

    var errorDescription: String? {
        switch self {
        case .httpStatus(let code, let body):
            return "HTTP \(code): \(body ?? "")"
        case .invalidResponse:
            return "Invalid response"
        case .decodeFailed(let message):
            return "Decode failed: \(message)"
        }
    }

    /// Только реальная ошибка сети. HTTP/декод — НЕ «нет интернета».
    static func isConnectivityFailure(_ error: Error?) -> Bool {
        guard let error else { return false }

        if case ConfigFetchError.httpStatus = error { return false }
        if case ConfigFetchError.decodeFailed = error { return false }
        if case ConfigFetchError.invalidResponse = error { return false }

        guard let urlError = error as? URLError else { return false }

        switch urlError.code {
        case .notConnectedToInternet,
             .networkConnectionLost,
             .cannotConnectToHost,
             .cannotFindHost,
             .dnsLookupFailed,
             .dataNotAllowed,
             .internationalRoamingOff:
            return true
        default:
            return false
        }
    }
}

private struct ConfigService {
    let endpoint: URL

    /// Ключи, которые должны попасть в URL WebView (экран «Передача параметров»).
    private static let siteTransferKeys: [String] = [
        "sub_id_1", "sub_id_2", "sub_id_3", "sub_id_4", "sub_id_5",
        "sub_id_6", "sub_id_7", "sub_id_8", "sub_id_9", "sub_id_10", "sub_id_11",
        "extra_param_1", "extra_param_2", "extra_param_3", "extra_param_4",
        "extra_param_5", "extra_param_6", "extra_param_7", "extra_param_8",
        "deep_link_value", "advertising_id"
    ]

    func fetchConfig(timeout: TimeInterval) async throws -> NormalizedConfigResponse {
        let payload = await buildPayload()
        logPayload(payload, label: "prepared config payload (will send to server + merge into WebView URL)")

        // 1) POST JSON как в FeatherRoute
        if let result = try await attempt(
            method: "POST",
            contentType: .json,
            payload: payload,
            timeout: timeout
        ), result.httpStatus == 200, result.response.ok, let url = result.response.url {
            return enriched(result.response, payload: payload, baseURL: url)
        }

        // 2) POST form — на coopcliimate.com JSON POST отдаёт 404, form принимает
        if let result = try await attempt(
            method: "POST",
            contentType: .form,
            payload: payload,
            timeout: timeout
        ), result.httpStatus == 200, result.response.ok, let url = result.response.url {
            return enriched(result.response, payload: payload, baseURL: url)
        }

        // 3) GET fallback
        if let result = try await attempt(
            method: "GET",
            contentType: .none,
            payload: payload,
            timeout: timeout
        ), result.httpStatus == 200, result.response.ok, let url = result.response.url {
            return enriched(result.response, payload: payload, baseURL: url)
        }

        throw ConfigFetchError.httpStatus(404, body: "config endpoint rejected all request formats")
    }

    private enum BodyFormat {
        case json
        case form
        case none
    }

    private struct RawResult {
        let response: NormalizedConfigResponse
        let httpStatus: Int
        let rawBody: String?
    }

    private func attempt(
        method: String,
        contentType: BodyFormat,
        payload: [String: Any],
        timeout: TimeInterval
    ) async throws -> RawResult? {
        do {
            return try await performRequest(
                method: method,
                contentType: contentType,
                payload: payload,
                timeout: timeout
            )
        } catch {
            if ConfigFetchError.isConnectivityFailure(error) {
                throw error
            }
            return nil
        }
    }

    private func enriched(
        _ response: NormalizedConfigResponse,
        payload: [String: Any],
        baseURL: URL
    ) -> NormalizedConfigResponse {
        let mergedURL = Self.mergeTransferParams(into: baseURL, from: payload)
        return NormalizedConfigResponse(
            ok: response.ok,
            message: response.message,
            url: mergedURL,
            expires: response.expires
        )
    }

    /// Дозаполняет пустые query-параметры значениями, собранными приложением (ТЗ / FeatherRoute).
    static func mergeTransferParams(into url: URL, from payload: [String: Any]) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }

        var items = components.queryItems ?? []
        var indexByName: [String: Int] = [:]
        for (index, item) in items.enumerated() {
            indexByName[item.name] = index
        }

        for key in siteTransferKeys {
            let value = stringify(payload[key])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !value.isEmpty else { continue }

            if let existingIndex = indexByName[key] {
                let current = items[existingIndex].value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                // Сервер сейчас часто отдаёт пустые значения / placeholder `campaign`.
                if current.isEmpty || current.lowercased() == "campaign" {
                    items[existingIndex] = URLQueryItem(name: key, value: value)
                }
            } else {
                indexByName[key] = items.count
                items.append(URLQueryItem(name: key, value: value))
            }
        }

        components.queryItems = items.isEmpty ? nil : items
        return components.url ?? url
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

    private func performRequest(
        method: String,
        contentType: BodyFormat,
        payload: [String: Any],
        timeout: TimeInterval
    ) async throws -> RawResult {
        var requestURL = endpoint
        var request = URLRequest(url: requestURL)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = timeout

        switch contentType {
        case .json:
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])
        case .form:
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.formURLEncodedBody(from: payload).data(using: .utf8)
        case .none:
            if method == "GET", var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) {
                components.queryItems = Self.queryItems(from: payload)
                if let withQuery = components.url {
                    requestURL = withQuery
                    request.url = withQuery
                }
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config)


        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ConfigFetchError.invalidResponse
        }

        let rawBody = String(data: data, encoding: .utf8)
        if let rawBody, !rawBody.isEmpty {
        }

        if http.statusCode != 200 {
            return RawResult(
                response: NormalizedConfigResponse(ok: false, message: nil, url: nil, expires: nil),
                httpStatus: http.statusCode,
                rawBody: rawBody
            )
        }

        do {
            let decoded = try JSONDecoder().decode(ConfigResponse.self, from: data)
            let normalized = NormalizedConfigResponse(
                ok: decoded.isOK,
                message: decoded.message,
                url: decoded.urlValue,
                expires: decoded.expiresValue
            )
            return RawResult(response: normalized, httpStatus: http.statusCode, rawBody: rawBody)
        } catch {
            throw ConfigFetchError.decodeFailed(error.localizedDescription)
        }
    }

    private static func formURLEncodedBody(from payload: [String: Any]) -> String {
        queryItems(from: payload)
            .map { item in
                let name = item.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? item.name
                let value = (item.value ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                return "\(name)=\(value)"
            }
            .joined(separator: "&")
    }

    private static func queryItems(from payload: [String: Any]) -> [URLQueryItem] {
        payload.keys.sorted().compactMap { key in
            guard let value = stringify(payload[key]) else { return nil }
            // Вложенные объекты/массивы в form не отправляем.
            if value.hasPrefix("{") || value.hasPrefix("[") { return nil }
            return URLQueryItem(name: key, value: value)
        }
    }

    private func buildPayload() async -> [String: Any] {
        var body = AttributionCollector.shared.mergedAttributionPayload()

        for (key, value) in makeClientFields() {
            body[key] = value
        }

        if let push = await fetchFCMToken() {
            body["push_token"] = push
        } else {
        }

        ConfigPayloadMapper.applyMappedFields(to: &body)
        return body
    }

    private func makeClientFields() -> [String: Any] {
        #if canImport(AppsFlyerLib)
        let afID = AppsFlyerLib.shared().getAppsFlyerUID()
        #else
        let afID = ""
        #endif

        let advertisingID = AdvertisingIdentifier.valueForPayload()

        return [
            "af_id": afID,
            "bundle_id": IntegrationConfig.bundleID,
            "os": "iOS",
            "store_id": IntegrationConfig.storeID,
            "locale": Locale.current.identifier,
            "firebase_project_id": IntegrationConfig.firebaseProjectID,
            "advertising_id": advertisingID
        ]
    }

    private func fetchFCMToken() async -> String? {
        #if canImport(FirebaseMessaging)
        return await withCheckedContinuation { continuation in
            var didResume = false

            func resume(with token: String?) {
                guard !didResume else { return }
                didResume = true
                continuation.resume(returning: token)
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                resume(with: nil)
            }

            Messaging.messaging().token { token, error in
                if let error {
                }
                resume(with: token)
            }
        }
        #else
        return nil
        #endif
    }

    private func logPayload(_ payload: [String: Any], label: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
    }
}
