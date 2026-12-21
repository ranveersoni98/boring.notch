//
//  BluetoothActivityManager.swift
//  boringNotch
//
//  Tracks Bluetooth device connections and surfaces them as notch live activities.
//

import AppKit
import Defaults
import Foundation
import IOBluetooth
import SwiftUI

@MainActor
final class BluetoothActivityManager: NSObject, ObservableObject {
    static let shared = BluetoothActivityManager()

    /// Name of the device from the most recent connection event.
    @Published private(set) var lastEventDeviceName: String = ""
    /// Whether the most recent event was a connection (true) or disconnection (false).
    @Published private(set) var lastEventConnected: Bool = true
    /// Names of all Bluetooth devices that are currently connected.
    @Published private(set) var connectedDeviceNames: [String] = []

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var wakeObserver: NSObjectProtocol?
    private var knownConnectedDevices: [String: String] = [:]
    private var started = false

    private override init() {
        super.init()
        start()
    }

    func start() {
        guard !started else { return }
        started = true

        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(bluetoothDeviceConnected(_:device:))
        )

        // Seed the current state without showing a notification for devices that
        // were already connected when the app launched.
        refreshConnectedDevices(notify: false)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                self?.refreshConnectedDevices(notify: true)
            }
        }
    }

    func stop() {
        connectNotification?.unregister()
        connectNotification = nil

        for notification in disconnectNotifications.values {
            notification.unregister()
        }
        disconnectNotifications.removeAll()

        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        started = false
        knownConnectedDevices.removeAll()
        connectedDeviceNames = []
    }

    // MARK: - IOBluetooth notifications

    @objc nonisolated private func bluetoothDeviceConnected(
        _ notification: IOBluetoothUserNotification,
        device: IOBluetoothDevice
    ) {
        Task { @MainActor [weak self] in
            self?.handleDeviceEvent(device: device, connected: true)
        }
    }

    @objc nonisolated private func bluetoothDeviceDisconnected(
        _ notification: IOBluetoothUserNotification,
        device: IOBluetoothDevice
    ) {
        Task { @MainActor [weak self] in
            self?.handleDeviceEvent(device: device, connected: false)
        }
    }

    private func handleDeviceEvent(device: IOBluetoothDevice, connected: Bool) {
        guard started, let address = device.addressString else { return }

        let name: String
        if connected {
            registerDisconnectNotification(for: device, address: address)
            guard knownConnectedDevices[address] == nil else { return }
            name = displayName(device)
            knownConnectedDevices[address] = name
        } else {
            disconnectNotifications.removeValue(forKey: address)?.unregister()
            guard let previousName = knownConnectedDevices.removeValue(forKey: address) else { return }
            name = previousName
        }

        connectedDeviceNames = knownConnectedDevices.values.sorted()
        emitActivity(name: name, address: address, connected: connected)
    }

    private func registerDisconnectNotification(for device: IOBluetoothDevice, address: String) {
        guard disconnectNotifications[address] == nil else { return }
        disconnectNotifications[address] = device.register(
            forDisconnectNotification: self,
            selector: #selector(bluetoothDeviceDisconnected(_:device:))
        )
    }

    // MARK: - Startup and wake reconciliation

    private func refreshConnectedDevices(notify: Bool) {
        guard started else { return }
        var currentDevices: [String: String] = [:]
        for device in pairedDevices() where device.isConnected() {
            guard let address = device.addressString else { continue }
            currentDevices[address] = displayName(device)
            registerDisconnectNotification(for: device, address: address)
        }

        let previousDevices = knownConnectedDevices
        knownConnectedDevices = currentDevices
        connectedDeviceNames = currentDevices.values.sorted()

        guard notify else { return }
        for address in previousDevices.keys.sorted() where currentDevices[address] == nil {
            disconnectNotifications.removeValue(forKey: address)?.unregister()
            emitActivity(name: previousDevices[address] ?? "Bluetooth Device", address: address, connected: false)
        }
        for address in currentDevices.keys.sorted() where previousDevices[address] == nil {
            emitActivity(name: currentDevices[address] ?? "Bluetooth Device", address: address, connected: true)
        }
    }

    private func pairedDevices() -> [IOBluetoothDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
    }

    // MARK: - Presentation

    private func emitActivity(name: String, address: String, connected: Bool) {
        guard Defaults[.showBluetoothNotifications] else { return }
        lastEventDeviceName = name
        lastEventConnected = connected
        BoringViewCoordinator.shared.toggleExpandingView(
            status: true, type: .bluetooth, value: connected ? 1 : 0,
            deviceName: name, deviceIdentifier: address
        )
    }

    private func displayName(_ device: IOBluetoothDevice) -> String {
        if let name = device.name, !name.isEmpty {
            return name
        }
        if let nameOrAddress = device.nameOrAddress, !nameOrAddress.isEmpty {
            return nameOrAddress
        }
        return device.addressString ?? "Bluetooth Device"
    }
}
