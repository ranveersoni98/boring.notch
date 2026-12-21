import ActivityKit

@available(macOS 27.3, *)
struct BatteryAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let percent: Int
        let charging: Bool
        let pluggedIn: Bool
        var symbol: String {
            if charging { return "battery.100.bolt" }
            if pluggedIn { return "powerplug.fill" }
            return "battery.\(min(4, max(0, (percent + 12) / 25)) * 25)"
        }
    }
}
