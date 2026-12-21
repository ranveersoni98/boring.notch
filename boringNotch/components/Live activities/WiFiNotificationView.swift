//
//  WiFiNotificationView.swift
//  boringNotch
//
//  Created by Antigravity on 2026-08-31.
//

import Defaults
import SwiftUI

struct WiFiNotificationView: View {
    var isConnected: Bool
    var ssid: String

    var body: some View {
        NotchActivityRow(
            icon: isConnected ? "wifi" : "wifi.slash",
            tint: isConnected ? .blue : .orange,
            title: isConnected && !ssid.isEmpty ? Text(ssid) : Text("Wi-Fi"),
            subtitle: Text(isConnected ? "Connected" : "Disconnected")
        ) {
            EmptyView()
        }
    }
}

struct NotchActivityRow<Trailing: View>: View {
    let icon: String
    let tint: Color
    let title: Text
    var subtitle: Text? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .contentTransition(.symbolEffect(.automatic))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                title.font(.system(size: 12, weight: .semibold))
                subtitle?
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            trailing()
        }
        .foregroundStyle(.white)
    }
}

struct NotchDeviceActivityView: View {
    let event: ExpandedItem
    var compact = false
    @ObservedObject private var batteryModel = BatteryStatusViewModel.shared

    var body: some View {
        switch event.type {
        case .battery:
            let status = event.batteryStatus
            NotchActivityRow(
                icon: status?.icon ?? batteryModel.statusIcon,
                tint: status?.color ?? batteryModel.statusColor,
                title: Text(status?.text ?? batteryModel.statusText),
                subtitle: Defaults[.showChargingWattage] && batteryModel.isPluggedIn && batteryModel.maxAdapterWatts > 0
                    ? Text("\(batteryModel.maxAdapterWatts)W adapter") : nil
            ) {
                HStack(spacing: 6) {
                    if Defaults[.showBatteryPercentage] {
                        Text("\(Int(batteryModel.levelBattery))%")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(status?.color ?? batteryModel.statusColor)
                            .contentTransition(.numericText())
                    }
                    if !compact {
                        BatteryView(
                            levelBattery: batteryModel.levelBattery,
                            isPluggedIn: batteryModel.isPluggedIn,
                            isCharging: batteryModel.isCharging,
                            isInLowPowerMode: batteryModel.isInLowPowerMode,
                            batteryWidth: 28,
                            isForNotification: true
                        )
                    }
                }
                .fixedSize()
                .padding(.trailing, 2)
            }
        case .wifi:
            WiFiNotificationView(
                isConnected: event.value == 1,
                ssid: event.deviceName
            )
        case .bluetooth:
            BluetoothNotificationView(
                isConnected: event.value == 1,
                deviceName: event.deviceName
            )
        default:
            EmptyView()
        }
    }
}
