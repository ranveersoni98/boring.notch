import CoreWLAN
import Defaults
import Foundation
import Network

@MainActor
final class WiFiActivityManager: NSObject, ObservableObject, CWEventDelegate {
    static let shared = WiFiActivityManager()

    @Published private(set) var isConnected = false
    @Published private(set) var ssid = ""
    @Published private(set) var isWiFiEnabled = false

    private var pathMonitor: NWPathMonitor?
    private let pathMonitorQueue = DispatchQueue(label: "com.boringNotch.wifiMonitor", qos: .utility)
    private let client = CWWiFiClient.shared()
    private var monitoring: [CWEventType] = []
    private var refresh: Task<Void, Never>?
    private var hasInitialPath = false
    private var pathIsConnected = false

    private override init() {
        super.init()
        startMonitoring()
    }

    func startMonitoring() {
        guard pathMonitor == nil else { return }
        hasInitialPath = false
        pathIsConnected = false
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
            let connected = path.status == .satisfied
            Task { @MainActor in
                guard let self, let monitor, self.pathMonitor === monitor else { return }
                self.pathIsConnected = connected
                self.updateCurrentState(postNotification: self.hasInitialPath)
                self.hasInitialPath = true
            }
        }
        monitor.start(queue: pathMonitorQueue)

        client.delegate = self
        for event in [CWEventType.ssidDidChange, .linkDidChange, .powerDidChange] {
            do {
                try client.startMonitoringEvent(with: event)
                monitoring.append(event)
            } catch {
                NSLog("CoreWLAN event unavailable: %@", error.localizedDescription)
            }
        }
    }

    nonisolated func ssidDidChangeForWiFiInterface(withName name: String) { changed() }
    nonisolated func linkDidChangeForWiFiInterface(withName name: String) { changed() }
    nonisolated func powerStateDidChangeForWiFiInterface(withName name: String) { changed() }

    nonisolated private func changed() {
        Task { @MainActor [weak self] in
            guard let self, pathMonitor != nil else { return }
            refresh?.cancel()
            refresh = Task {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                self.updateCurrentState(postNotification: self.hasInitialPath)
            }
        }
    }

    func stopMonitoring() {
        pathMonitor?.cancel()
        pathMonitor = nil
        refresh?.cancel()
        client.delegate = nil
        for event in monitoring { try? client.stopMonitoringEvent(with: event) }
        monitoring.removeAll()
        hasInitialPath = false
    }

    private func updateCurrentState(postNotification: Bool) {
        let interface = CWWiFiClient.shared().interface()
        let powerOn = interface?.powerOn() ?? false
        let currentSSID = powerOn ? (interface?.ssid() ?? "") : ""
        let connected = powerOn && (pathIsConnected || !currentSSID.isEmpty)
        let connectionChanged = connected != isConnected
        let networkChanged = connected && !currentSSID.isEmpty && !ssid.isEmpty && currentSSID != ssid

        isWiFiEnabled = powerOn
        isConnected = connected
        ssid = connected ? currentSSID : ""

        guard postNotification, connectionChanged || networkChanged,
              Defaults[.showWiFiNotifications] else { return }
        BoringViewCoordinator.shared.toggleExpandingView(
            status: true, type: .wifi, value: connected ? 1 : 0, deviceName: ssid
        )
    }
}
