import Foundation
import Network

final class NetworkMonitor {
    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.climatewheather.CoopClimate.network.monitor")

    private(set) var isConnected = false
    private(set) var didReceiveInitialUpdate = false

    private var currentPath: NWPath?
    private var onConnectivityRestored: (() -> Void)?
    private var pendingReadyHandlers: [() -> Void] = []
    private var didScheduleReadyFallback = false

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.currentPath = path

            let connected = path.status == .satisfied
            let wasDisconnected = self.didReceiveInitialUpdate && !self.isConnected
            self.isConnected = connected

            if !self.didReceiveInitialUpdate {
                self.didReceiveInitialUpdate = true
                self.flushReadyHandlers()
            }

            if connected, wasDisconnected {
                DispatchQueue.main.async {
                    self.onConnectivityRestored?()
                }
            }
        }
        monitor.start(queue: queue)
        scheduleReadyFallback()
    }

    func setConnectivityRestoredHandler(_ handler: (() -> Void)?) {
        onConnectivityRestored = handler
    }

    func whenReady(_ handler: @escaping () -> Void) {
        if didReceiveInitialUpdate {
            DispatchQueue.main.async(execute: handler)
        } else {
            pendingReadyHandlers.append(handler)
        }
    }

    private func scheduleReadyFallback() {
        guard !didScheduleReadyFallback else { return }
        didScheduleReadyFallback = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, !self.didReceiveInitialUpdate else { return }

            if let path = self.currentPath {
                self.isConnected = path.status == .satisfied
            } else {
                self.isConnected = true
            }

            self.didReceiveInitialUpdate = true
            self.flushReadyHandlers()
        }
    }

    private func flushReadyHandlers() {
        let handlers = pendingReadyHandlers
        pendingReadyHandlers.removeAll()
        DispatchQueue.main.async {
            handlers.forEach { $0() }
        }
    }
}
