import Combine
import Foundation
import IOKit
import IOKit.ps

/// Publishes a coherent snapshot of the Mac's battery and power adapter.
@MainActor
final class BatteryActivityManager {
    static let shared = BatteryActivityManager()

    @Published private(set) var info: BatteryInfo?

    private var batterySource: CFRunLoopSource?
    private var powerModeObservation: AnyCancellable?

    private init() {
        refresh()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let manager = Unmanaged<BatteryActivityManager>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { manager.refresh() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() {
            batterySource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }

        powerModeObservation = NotificationCenter.default
            .publisher(for: NSNotification.Name.NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    private func refresh() {
        guard let snapshot = readBatteryInfo(), snapshot != info else { return }
        info = snapshot
    }

    private func readBatteryInfo() -> BatteryInfo? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        let descriptions = sources.compactMap { source in
            IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any]
        }
        let available = descriptions.filter { ($0[kIOPSIsPresentKey] as? Bool) != false }
        let internalBattery = available.first {
            ($0[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
                || ($0[kIOPSTransportTypeKey] as? String) == kIOPSInternalType
        }
        guard let description = internalBattery ?? available.first(where: {
            ($0[kIOPSTypeKey] as? String) == kIOPSUPSType
        }),
              let current = description[kIOPSCurrentCapacityKey] as? Float,
              let powerSource = description[kIOPSPowerSourceStateKey] as? String else {
            return nil
        }

        let maxCapacity = description[kIOPSMaxCapacityKey] as? Float ?? 100
        guard maxCapacity > 0 else { return nil }

        let isPluggedIn = powerSource == kIOPSACPowerValue
        let adapter = isPluggedIn
            ? IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any]
            : nil

        return BatteryInfo(
            isPluggedIn: isPluggedIn,
            isCharging: isPluggedIn && (description[kIOPSIsChargingKey] as? Bool ?? false),
            currentCapacity: min(max(current / maxCapacity * 100, 0), 100),
            maxCapacity: getBatteryHealthCapacity(),
            isInLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            timeToFullCharge: description[kIOPSTimeToFullChargeKey] as? Int ?? 0,
            timeToDischarge: description[kIOPSTimeToEmptyKey] as? Int ?? 0,
            maxAdapterWatts: adapter?[kIOPSPowerAdapterWattsKey as String] as? Int ?? 0
        )
    }

    /// Reads the user-visible battery health capacity from the smart battery registry.
    private func getBatteryHealthCapacity() -> Float? {
        let batteryService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard batteryService != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(batteryService) }

        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(batteryService, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let batteryProperties = properties?.takeRetainedValue() as? [String: Any],
              let designCapacity = (batteryProperties["DesignCapacity"] as? NSNumber)?.floatValue,
              designCapacity > 0,
              let fullChargeCapacity = ((batteryProperties["NominalChargeCapacity"] ?? batteryProperties["AppleRawMaxCapacity"])
                as? NSNumber)?.floatValue,
              fullChargeCapacity > 0 else {
            return nil
        }

        let healthPercentage = (fullChargeCapacity / designCapacity) * 100
        return min(max((healthPercentage / 5).rounded() * 5, 0), 100)
    }

    deinit {
        if let batterySource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), batterySource, .commonModes)
        }
    }
}

struct BatteryInfo: Equatable {
    var isPluggedIn = false
    var isCharging = false
    var currentCapacity: Float = 0
    var maxCapacity: Float?
    var isInLowPowerMode = false
    var timeToFullCharge = 0
    var timeToDischarge = 0
    var maxAdapterWatts = 0
}
