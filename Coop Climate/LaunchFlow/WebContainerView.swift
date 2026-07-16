import SwiftUI
import WebKit
import UIKit

enum WebRouteKeys {
    static let pushURL = "coop.web.push.url"
    static let routeURL = "coop.web.route.url"
    static let cookieJar = "coop.web.cookie.site"
}

extension Notification.Name {
    static let siteWake = Notification.Name("siteWake")
}

enum WebUserAgent {
    static func safariMobile() -> String {
        let osVersion = UIDevice.current.systemVersion.replacingOccurrences(of: ".", with: "_")
        if UIDevice.current.userInterfaceIdiom == .pad {
            return "Mozilla/5.0 (iPad; CPU OS \(osVersion) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
        }
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(osVersion) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
    }
}

enum WebRouteStorage {
    static func persist(_ url: URL) {
        UserDefaults.standard.set(url.absoluteString, forKey: WebRouteKeys.routeURL)
    }

    static func persistPushURL(_ urlString: String) {
        UserDefaults.standard.set(urlString, forKey: WebRouteKeys.pushURL)
        NotificationCenter.default.post(name: .siteWake, object: nil)
    }

    static func persistPushURL(_ url: URL) {
        persistPushURL(url.absoluteString)
    }
}

struct WebContainerView: View {
    let url: URL

    @State private var targetURL: String?
    @State private var isActive = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if isActive, let urlString = targetURL, let resolved = URL(string: urlString) {
                WebSurfaceBridge(url: resolved)
                    .ignoresSafeArea(.keyboard, edges: .bottom)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { bootstrap() }
        .onReceive(NotificationCenter.default.publisher(for: .siteWake)) { _ in
            applyPushReload()
        }
    }

    private func bootstrap() {
        WebRouteStorage.persist(url)

        let oneShot = UserDefaults.standard.string(forKey: WebRouteKeys.pushURL)
        let stored = UserDefaults.standard.string(forKey: WebRouteKeys.routeURL) ?? url.absoluteString
        targetURL = oneShot ?? stored
        isActive = true

        if oneShot != nil {
            UserDefaults.standard.removeObject(forKey: WebRouteKeys.pushURL)
        }
    }

    private func applyPushReload() {
        guard let oneShot = UserDefaults.standard.string(forKey: WebRouteKeys.pushURL), !oneShot.isEmpty else {
            return
        }

        isActive = false
        targetURL = oneShot
        UserDefaults.standard.removeObject(forKey: WebRouteKeys.pushURL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isActive = true
        }
    }
}

private struct WebSurfaceBridge: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> WebSurfaceSession {
        WebSurfaceSession()
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = makeConfiguredWebView(session: context.coordinator)
        context.coordinator.webView = webView
        context.coordinator.open(url, in: webView)
        Task { await context.coordinator.restoreCookies(into: webView) }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    private func makeConfiguredWebView(session: WebSurfaceSession) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.processPool = WKProcessPool()

        let preferences = WKPreferences()
        preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.preferences = preferences

        let contentController = WKUserContentController()
        let viewportScript = WKUserScript(
            source: """
            (function() {
                const meta = document.createElement('meta');
                meta.name = 'viewport';
                meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no';
                document.head.appendChild(meta);
                const style = document.createElement('style');
                style.textContent = `body{touch-action:pan-x pan-y;-webkit-user-select:none;}input,textarea{font-size:16px!important;}`;
                document.head.appendChild(style);
                document.addEventListener('gesturestart', e => e.preventDefault());
                document.addEventListener('gesturechange', e => e.preventDefault());
            })();
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        contentController.addUserScript(viewportScript)
        configuration.userContentController = contentController
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let pagePreferences = WKWebpagePreferences()
        pagePreferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences = pagePreferences

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = WebUserAgent.safariMobile()
        webView.scrollView.minimumZoomScale = 1.0
        webView.scrollView.maximumZoomScale = 1.0
        webView.scrollView.bounces = false
        webView.scrollView.bouncesZoom = false
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = session
        webView.uiDelegate = session
        return webView
    }
}

private final class WebSurfaceSession: NSObject {
    weak var webView: WKWebView?

    private var redirectCount = 0
    private let maxRedirects = 70
    private var lastURL: URL?
    private var checkpoint: URL?
    private var popups: [WKWebView] = []
    private let cookieJar = WebRouteKeys.cookieJar

    func open(_ url: URL, in webView: WKWebView) {
        redirectCount = 0
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        webView.load(request)
    }

    func restoreCookies(into webView: WKWebView) async {
        guard
            let cookieData = UserDefaults.standard.object(forKey: cookieJar)
                as? [String: [String: [HTTPCookiePropertyKey: AnyObject]]]
        else { return }

        let cookieStore = webView.configuration.websiteDataStore.httpCookieStore
        let cookies = cookieData.values
            .flatMap(\.values)
            .compactMap { HTTPCookie(properties: $0 as [HTTPCookiePropertyKey: Any]) }

        for cookie in cookies {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                cookieStore.setCookie(cookie) {
                    continuation.resume()
                }
            }
        }
    }

    private func persistCookies(from webView: WKWebView) {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }

            var cookieData: [String: [String: [HTTPCookiePropertyKey: Any]]] = [:]
            for cookie in cookies {
                var domainCookies = cookieData[cookie.domain] ?? [:]
                if let properties = cookie.properties {
                    domainCookies[cookie.name] = properties
                }
                cookieData[cookie.domain] = domainCookies
            }
            UserDefaults.standard.set(cookieData, forKey: self.cookieJar)
        }
    }
}

extension WebSurfaceSession: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        lastURL = url
        let scheme = (url.scheme ?? "").lowercased()
        let path = url.absoluteString.lowercased()
        let allowedSchemes: Set<String> = ["http", "https", "about", "blob", "data", "javascript", "file"]
        let specialPrefixes = ["srcdoc", "about:blank", "about:srcdoc"]

        let isAllowed =
            allowedSchemes.contains(scheme)
            || specialPrefixes.contains(where: { path.hasPrefix($0) })
            || path == "about:blank"

        if isAllowed {
            decisionHandler(.allow)
        } else {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        redirectCount += 1
        if redirectCount > maxRedirects {
            webView.stopLoading()
            if let recovery = lastURL {
                webView.load(URLRequest(url: recovery))
            }
            redirectCount = 0
            return
        }
        lastURL = webView.url
        persistCookies(from: webView)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let current = webView.url {
            checkpoint = current
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let current = webView.url {
            checkpoint = current
        }
        redirectCount = 0
        persistCookies(from: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorHTTPTooManyRedirects, let recovery = lastURL {
            webView.load(URLRequest(url: recovery))
        }
    }

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

extension WebSurfaceSession: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil else { return nil }
        guard let parentView = webView.superview else { return nil }

        let popup = WKWebView(frame: webView.bounds, configuration: configuration)
        popup.customUserAgent = WebUserAgent.safariMobile()
        popup.navigationDelegate = self
        popup.uiDelegate = self
        popup.allowsBackForwardNavigationGestures = true

        parentView.addSubview(popup)
        popup.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            popup.topAnchor.constraint(equalTo: webView.topAnchor),
            popup.bottomAnchor.constraint(equalTo: webView.bottomAnchor),
            popup.leadingAnchor.constraint(equalTo: webView.leadingAnchor),
            popup.trailingAnchor.constraint(equalTo: webView.trailingAnchor)
        ])

        let swipeClose = UIPanGestureRecognizer(target: self, action: #selector(handlePopupPan(_:)))
        swipeClose.delegate = self
        popup.scrollView.panGestureRecognizer.require(toFail: swipeClose)
        popup.addGestureRecognizer(swipeClose)
        popups.append(popup)

        if let url = navigationAction.request.url, url.absoluteString != "about:blank" {
            popup.load(navigationAction.request)
        }

        return popup
    }

    @objc private func handlePopupPan(_ recognizer: UIPanGestureRecognizer) {
        guard let popupView = recognizer.view else { return }

        let translation = recognizer.translation(in: popupView)
        let velocity = recognizer.velocity(in: popupView)

        switch recognizer.state {
        case .changed:
            if translation.x > 0 {
                popupView.transform = CGAffineTransform(translationX: translation.x, y: 0)
            }
        case .ended, .cancelled:
            let shouldClose = translation.x > popupView.bounds.width * 0.4 || velocity.x > 800
            if shouldClose {
                UIView.animate(withDuration: 0.25, animations: {
                    popupView.transform = CGAffineTransform(translationX: popupView.bounds.width, y: 0)
                }) { [weak self] _ in
                    self?.dismissTopPopup()
                }
            } else {
                UIView.animate(withDuration: 0.2) {
                    popupView.transform = .identity
                }
            }
        default:
            break
        }
    }

    private func dismissTopPopup() {
        guard let last = popups.last else { return }
        last.removeFromSuperview()
        popups.removeLast()
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let index = popups.firstIndex(of: webView) {
            webView.removeFromSuperview()
            popups.remove(at: index)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

extension WebSurfaceSession: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else {
            return false
        }
        let velocity = pan.velocity(in: view)
        let translation = pan.translation(in: view)
        return translation.x > 0 && abs(velocity.x) > abs(velocity.y)
    }
}
