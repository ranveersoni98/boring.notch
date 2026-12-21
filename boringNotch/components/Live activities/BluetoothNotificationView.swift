//
//  BluetoothNotificationView.swift
//  boringNotch
//
//  Compact live activity shown in the closed notch when a Bluetooth device
//  connects or disconnects.
//

import SwiftUI

struct BluetoothNotificationView: View {
    var isConnected: Bool
    var deviceName: String

    private var symbolName: String {
        let lowercasedName = deviceName.lowercased()

        if lowercasedName.contains("airpods max") {
            return isConnected ? "airpodsmax" : "headphones"
        }
        if lowercasedName.contains("airpods pro") {
            return isConnected ? "airpodspro" : "headphones"
        }
        if lowercasedName.contains("airpods") {
            return isConnected ? "airpods" : "headphones"
        }
        if lowercasedName.contains("beats") || lowercasedName.contains("headphone") {
            return "headphones"
        }
        return isConnected
            ? "antenna.radiowaves.left.and.right"
            : "antenna.radiowaves.left.and.right.slash"
    }

    var body: some View {
        NotchActivityRow(
            icon: symbolName,
            tint: isConnected ? .blue : .orange,
            title: deviceName.isEmpty ? Text("Bluetooth Device") : Text(deviceName),
            subtitle: Text(isConnected ? "Connected" : "Disconnected")
        ) {
            EmptyView()
        }
    }
}
