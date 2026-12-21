//
//  BatterySettingsView.swift
//  boringNotch
//
//  Created by Richard Kunkli on 07/08/2024.
//

import Defaults
import SwiftUI

struct Charge: View {
    var body: some View {
        Form {
            if #available(macOS 27.3, *) { NativeBatteryControls() }
            Section {
                Defaults.Toggle(key: .showBatteryIndicator) {
                    Text("Show battery indicator")
                }
                Defaults.Toggle(key: .showPowerStatusNotifications) {
                    Text("Show power status notifications")
                }
                Defaults.Toggle(key: .showWiFiNotifications) {
                    Text("Show Wi-Fi notifications")
                }
                Defaults.Toggle(key: .showBluetoothNotifications) {
                    Text("Show Bluetooth notifications")
                }
            } header: {
                Text("General")
            }
            Section {
                Defaults.Toggle(key: .showBatteryPercentage) {
                    Text("Show battery percentage")
                }
                Defaults.Toggle(key: .showPowerStatusIcons) {
                    Text("Show power status icons")
                }
                Defaults.Toggle(key: .showChargingWattage) {
                    Text("Show charging wattage")
                }
            } header: {
                Text("Battery Information")
            }
        }
        .onAppear {
            Task { @MainActor in
                await XPCHelperClient.shared.isAccessibilityAuthorized()
            }
        }
        .accentColor(.effectiveAccent)
        .navigationTitle("Battery")
    }
}

@available(macOS 27.3, *)
private struct NativeBatteryControls: View {
    @ObservedObject private var session = BatteryLiveSession.shared

    var body: some View {
        Section("macOS Live Activity") {
            Button(session.active ? "End Battery Live Activity" : "Start Battery Live Activity") {
                session.toggle()
            }
            if let error = session.error { Text(error).foregroundStyle(.secondary) }
            Text("macOS chooses where to display the activity. This is separate from brief notch alerts.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
