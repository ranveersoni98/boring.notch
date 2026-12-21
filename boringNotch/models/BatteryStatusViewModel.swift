import ActivityKit
import Combine
import Defaults
import SwiftUI

@MainActor
final class BatteryStatusViewModel: ObservableObject {
    static let shared = BatteryStatusViewModel()

    enum LastStatus {
        case plugged(Bool, isCharging: Bool)
        case lowPower(Bool)
        case charging(isCharging: Bool, level: Float)

        var text: LocalizedStringKey {
            switch self {
            case .plugged(let plugged, let isCharging):
                if plugged && isCharging { return "Charging battery" }
                return plugged ? "Plugged In" : "Unplugged"
            case .lowPower(let enabled):
                return enabled ? "Low Power: On" : "Low Power: Off"
            case .charging(let isCharging, let level):
                if isCharging { return "Charging battery" }
                return level >= 100 ? "Full charge" : "Not charging"
            }
        }

        var icon: String {
            switch self {
            case .plugged(false, _): "powerplug.slash.fill"
            case .plugged(true, let isCharging), .charging(let isCharging, _):
                isCharging ? "bolt.fill" : "powerplug.fill"
            case .lowPower(let enabled): enabled ? "bolt.circle.fill" : "bolt.circle"
            }
        }

        var color: Color {
            switch self {
            case .plugged(let plugged, _): plugged ? .green : .orange
            case .lowPower(let enabled): enabled ? .yellow : .gray
            case .charging: .green
            }
        }
    }

    @Published private(set) var info: BatteryInfo
    private var lastStatus: LastStatus
    private var observation: AnyCancellable?

    var levelBattery: Float { info.currentCapacity }
    var maxCapacity: Float? { info.maxCapacity }
    var isPluggedIn: Bool { info.isPluggedIn }
    var isCharging: Bool { info.isCharging }
    var isInLowPowerMode: Bool { info.isInLowPowerMode }
    var timeToFullCharge: Int { info.timeToFullCharge }
    var timeToDischarge: Int { info.timeToDischarge }
    var maxAdapterWatts: Int { info.maxAdapterWatts }

    var statusText: LocalizedStringKey { lastStatus.text }
    var statusIcon: String { lastStatus.icon }
    var statusColor: Color { lastStatus.color }

    private init() {
        let manager = BatteryActivityManager.shared
        let initial = manager.info ?? BatteryInfo()
        info = initial
        lastStatus = .plugged(initial.isPluggedIn, isCharging: initial.isCharging)
        observation = manager.$info.dropFirst().compactMap { $0 }.sink { [weak self] snapshot in
            self?.update(with: snapshot)
        }
    }

    private func update(with snapshot: BatteryInfo) {
        // A plug event often changes the charge state too. Present one event for that snapshot.
        let status: LastStatus?
        if info.isPluggedIn != snapshot.isPluggedIn {
            status = .plugged(snapshot.isPluggedIn, isCharging: snapshot.isCharging)
        } else if snapshot.isPluggedIn && info.isCharging != snapshot.isCharging {
            status = .charging(isCharging: snapshot.isCharging, level: snapshot.currentCapacity)
        } else if info.isInLowPowerMode != snapshot.isInLowPowerMode {
            status = .lowPower(snapshot.isInLowPowerMode)
        } else {
            status = nil
        }

        withAnimation(StandardAnimations.interactive) {
            info = snapshot
            if let status { lastStatus = status }
        }

        if #available(macOS 27.3, *) { BatteryLiveSession.shared.refresh() }
        guard let status, Defaults[.showPowerStatusNotifications] else { return }
        BoringViewCoordinator.shared.toggleExpandingView(status: true, type: .battery, batteryStatus: status)
    }
}

@available(macOS 27.3, *)
@MainActor
final class BatteryLiveSession: ObservableObject {
    static let shared = BatteryLiveSession()
    @Published private(set) var active = false
    @Published private(set) var error: String?
    private var session: Activity<BatteryAttributes>?
    private var observation: Task<Void, Never>?
    private var updates: Task<Void, Never>?

    private init() {
        if let existing = Activity<BatteryAttributes>.activities.first { observe(existing) }
    }

    private var content: ActivityContent<BatteryAttributes.ContentState> {
        let battery = BatteryStatusViewModel.shared
        return ActivityContent(state: .init(percent: Int(battery.levelBattery),
            charging: battery.isCharging, pluggedIn: battery.isPluggedIn), staleDate: nil)
    }

    func toggle() {
        error = nil
        if let session {
            Task { await session.end(nil, dismissalPolicy: .immediate) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            error = "Live Activities are disabled in System Settings."
            return
        }
        do {
            observe(try Activity.request(attributes: BatteryAttributes(), content: content, pushType: nil))
        } catch { self.error = error.localizedDescription }
    }

    private func observe(_ activity: Activity<BatteryAttributes>) {
        session = activity
        active = true
        observation = Task {
            for await state in activity.activityStateUpdates {
                if state == .dismissed || state == .ended {
                    active = false
                    session = nil
                    updates?.cancel()
                    break
                }
            }
        }
    }

    func refresh() {
        guard let session else { return }
        updates?.cancel()
        updates = Task { await session.update(content) }
    }
}
