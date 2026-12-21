import Defaults
import SwiftUI

struct NotchDeviceActivityView: View {
    let event: ExpandedItem
    var compact = false
    var cameraGap: CGFloat = 0
    var bandHeight: CGFloat = 0
    @ObservedObject private var battery = BatteryStatusViewModel.shared

    private var connected: Bool { event.value == 1 }

    var body: some View {
        Group {
            if cameraGap > 0 {
                HStack(spacing: 0) {
                    Group {
                        if event.type == .battery {
                            batteryLabel
                                .minimumScaleFactor(0.8)
                        } else {
                            HStack(spacing: 5) {
                                leading
                                trailing
                            }
                            .accessibilityLabel(connected ? "Connected" : "Disconnected")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)

                    Color.clear.frame(width: cameraGap + 8)

                    Group {
                        if event.type == .battery {
                            HStack(spacing: 5) {
                                if Defaults[.showBatteryPercentage] { leading }
                                trailing
                            }
                        } else {
                            title
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 17)
                .font(.system(size: 12, weight: .semibold))
                .frame(height: bandHeight)
            } else {
                HStack(spacing: 8) {
                    leading
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        detail
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    trailing
                }
                .padding(.horizontal, compact ? 0 : 18)
            }
        }
        .foregroundStyle(.white)
        .font(.system(size: compact ? 12 : 13, weight: .semibold))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var batteryLabel: some View {
        switch event.batteryStatus {
        case .plugged(true, true), .charging(true, _):
            if Defaults[.showChargingWattage] && battery.maxAdapterWatts > 0 {
                Text("\(battery.maxAdapterWatts) W")
                    .accessibilityLabel(Text("Charging, \(battery.maxAdapterWatts) watts"))
            } else {
                Text("Charging")
            }
        default:
            title
        }
    }

    @ViewBuilder private var leading: some View {
        if event.type == .battery && Defaults[.showBatteryPercentage] {
            Text("\(Int(battery.levelBattery))%")
                .font(.callout)
                .monospacedDigit()
                .contentTransition(.numericText())
                .fixedSize()
        } else {
            Group {
                switch event.type {
                case .battery:
                    Image(systemName: event.batteryStatus?.icon ?? battery.statusIcon)
                case .bluetooth:
                    BluetoothNotificationView(isConnected: connected, deviceName: event.deviceName)
                default:
                    Image(systemName: connected ? "wifi" : "wifi.slash")
                }
            }
            .font(.system(size: compact ? 15 : 17, weight: .medium))
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var title: some View {
        if event.type == .battery {
            Text(event.batteryStatus?.text ?? battery.statusText)
        } else if !event.deviceName.isEmpty {
            Text(verbatim: event.deviceName).truncationMode(.middle)
        } else {
            Text(event.type == .wifi ? "Wi-Fi" : "Bluetooth")
        }
    }

    @ViewBuilder private var detail: some View {
        Group {
            if event.type != .battery {
                Text(connected ? "Connected" : "Disconnected")
            } else if Defaults[.showChargingWattage] && battery.isPluggedIn && battery.maxAdapterWatts > 0 {
                Text("\(battery.maxAdapterWatts) W")
            }
        }
        .font(.system(size: compact ? 10 : 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.64))
    }

    @ViewBuilder private var trailing: some View {
        if event.type == .battery {
            BatteryView(
                levelBattery: battery.levelBattery,
                isPluggedIn: battery.isPluggedIn,
                isCharging: battery.isCharging,
                isInLowPowerMode: battery.isInLowPowerMode,
                batteryWidth: compact ? 28 : 30,
                isForNotification: true
            )
            .fixedSize()
        } else {
            Image(systemName: connected ? "checkmark.circle.fill" : "minus.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.black, connected ? Color.green : Color.orange)
                .font(.system(size: compact ? 14 : 17, weight: .semibold))
                .accessibilityHidden(true)
        }
    }
}
