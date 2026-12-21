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
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        leading.frame(maxWidth: .infinity)
                        Color.clear.frame(width: cameraGap)
                        trailing.frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: bandHeight)

                    HStack(spacing: 7) {
                        title
                        detail.layoutPriority(1)
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 18)
                    .padding(.bottom, 8)
                }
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

    @ViewBuilder private var leading: some View {
        if event.type == .battery && Defaults[.showBatteryPercentage] {
            Text("\(Int(battery.levelBattery))%")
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
                batteryWidth: 28,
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
