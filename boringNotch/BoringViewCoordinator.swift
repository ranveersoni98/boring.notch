//
//  BoringViewCoordinator.swift
//  boringNotch
//
//  Created by Alexander on 2024-11-20.
//

import AppKit
import Combine
import Defaults
import SwiftUI

enum SneakContentType: Hashable {
    case brightness
    case volume
    case backlight
    case music
    case mic
    case battery
    case download
    case wifi
    case bluetooth

    var isSystemControl: Bool {
        switch self {
        case .volume, .brightness, .backlight, .mic: true
        default: false
        }
    }
}

struct sneakPeek {
    var show: Bool = false
    var type: SneakContentType = .music
    var value: CGFloat = 0
    var icon: String = ""
    var accent: Color? = nil
    var targetScreenUUID: String? = nil
}

struct SharedSneakPeek: Codable {
    var show: Bool
    var type: String
    var value: String
    var icon: String
}

enum BrowserType {
    case chromium
    case safari
}

struct ExpandedItem {
    var show: Bool = false
    var type: SneakContentType = .battery
    var value: CGFloat = 0
    var browser: BrowserType = .chromium
    var deviceName = ""
    var deviceIdentifier: String?
    var batteryStatus: BatteryStatusViewModel.LastStatus?

    var isDeviceActivity: Bool {
        switch type {
        case .battery, .wifi, .bluetooth: true
        default: false
        }
    }

    func hasSameSource(as other: ExpandedItem) -> Bool {
        type == other.type && deviceIdentifier == other.deviceIdentifier
    }

    var isEnabled: Bool {
        switch type {
        case .battery: Defaults[.showPowerStatusNotifications]
        case .wifi: Defaults[.showWiFiNotifications]
        case .bluetooth: Defaults[.showBluetoothNotifications]
        default: true
        }
    }
}

@MainActor
class BoringViewCoordinator: ObservableObject {
    static let shared = BoringViewCoordinator()

    @Published private(set) var lockSymbol: String?
    private var lockTask: Task<Void, Never>?

    func showLockTransition(locked: Bool) {
        lockTask?.cancel()
        lockSymbol = nil
        guard Defaults[.lockAnimation], !locked || Defaults[.showOnLockScreen] else { return }
        lockSymbol = locked ? "lock.open.fill" : "lock.fill"
        lockTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(350))
                lockSymbol = locked ? "lock.fill" : "lock.open.fill"
                try await Task.sleep(for: .milliseconds(1100))
                lockSymbol = nil
            } catch { return }
        }
    }

    @Published var currentView: NotchViews = .home
    @Published var helloAnimationRunning: Bool = false
    private var osdEnableTask: Task<Void, Never>?

    @AppStorage("firstLaunch") var firstLaunch: Bool = true
    @AppStorage("musicLiveActivityEnabled") var musicLiveActivityEnabled: Bool = true
    @AppStorage("currentMicStatus") var currentMicStatus: Bool = true

    @AppStorage("alwaysShowTabs") var alwaysShowTabs: Bool = true {
        didSet {
            if !alwaysShowTabs {
                openLastTabByDefault = false
                if ShelfStateViewModel.shared.isEmpty || !Defaults[.openShelfByDefault] {
                    currentView = .home
                }
            }
        }
    }

    @AppStorage("openLastTabByDefault") var openLastTabByDefault: Bool = false {
        didSet {
            if openLastTabByDefault {
                alwaysShowTabs = true
            }
        }
    }
    
    // Legacy storage for migration
    @AppStorage("preferred_screen_name") private var legacyPreferredScreenName: String?
    
    // New UUID-based storage
    @AppStorage("preferred_screen_uuid") var preferredScreenUUID: String? {
        didSet {
            if let uuid = preferredScreenUUID {
                selectedScreenUUID = uuid
            }
            NotificationCenter.default.post(name: Notification.Name.selectedScreenChanged, object: nil)
        }
    }

    @Published var selectedScreenUUID: String = NSScreen.main?.displayUUID ?? ""

    @Published var optionKeyPressed: Bool = true
    private var accessibilityObserver: Any?
    private var osdReplacementCancellable: AnyCancellable?
    private var boringShelfCancellable: AnyCancellable?
    private var osdSourceCancellables: [AnyCancellable] = []

    private init() {
        // Perform migration from name-based to UUID-based storage
        if preferredScreenUUID == nil, let legacyName = legacyPreferredScreenName {
            // Try to find screen by name and migrate to UUID
            if let screen = NSScreen.screens.first(where: { $0.localizedName == legacyName }),
               let uuid = screen.displayUUID {
                preferredScreenUUID = uuid
                NSLog("✅ Migrated display preference from name '\(legacyName)' to UUID '\(uuid)'")
            } else {
                // Fallback to main screen if legacy screen not found
                preferredScreenUUID = NSScreen.main?.displayUUID
                NSLog("⚠️ Could not find display named '\(legacyName)', falling back to main screen")
            }
            // Clear legacy value after migration
            legacyPreferredScreenName = nil
        } else if preferredScreenUUID == nil {
            // No legacy value, use main screen
            preferredScreenUUID = NSScreen.main?.displayUUID
        }
        
        selectedScreenUUID = preferredScreenUUID ?? NSScreen.main?.displayUUID ?? ""
        // Observe changes to accessibility authorization and react accordingly
        accessibilityObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.accessibilityAuthorizationChanged,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                if Defaults[.osdReplacement] {
                    await MediaKeyInterceptor.shared.start(promptIfNeeded: false)
                }
            }
        }

        XPCHelperClient.shared.startMonitoringAccessibilityAuthorization()

        // Observe changes to osdReplacement
        osdReplacementCancellable = Defaults.publisher(.osdReplacement)
            .sink { [weak self] change in
                Task { @MainActor in
                    guard let self = self else { return }

                    self.osdEnableTask?.cancel()
                    self.osdEnableTask = nil

                    if change.newValue {
                        self.osdEnableTask = Task { @MainActor in
                            await MediaKeyInterceptor.shared.start(promptIfNeeded: false)
                        }
                    } else {
                        MediaKeyInterceptor.shared.stop()
                    }
                    
                    self.applyOSDSources()
                }
            }
        // Observe changes to any of the OSD source selections
        osdSourceCancellables = [
            Defaults.publisher(.osdBrightnessSource).sink { [weak self] _ in Task { @MainActor in self?.applyOSDSources() } },
            Defaults.publisher(.osdVolumeSource).sink { [weak self] _ in Task { @MainActor in self?.applyOSDSources() } }
        ]
        boringShelfCancellable = Defaults.publisher(.boringShelf)
            .sink { [weak self] change in
                Task { @MainActor in
                    guard let self = self else { return }
                    if !change.newValue && self.currentView == .shelf {
                        self.currentView = .home
                    }
                }
            }

        Task { @MainActor in
            helloAnimationRunning = firstLaunch

            if Defaults[.osdReplacement] {
                await MediaKeyInterceptor.shared.start(promptIfNeeded: false)
            }
            self.applyOSDSources()
        }
    }
    
    @objc func sneakPeekEvent(_ notification: Notification) {
        let decoder = JSONDecoder()
        if let decodedData = try? decoder.decode(
            SharedSneakPeek.self, from: notification.userInfo?.first?.value as! Data)
        {
            let contentType =
                decodedData.type == "brightness"
                ? SneakContentType.brightness
                : decodedData.type == "volume"
                    ? SneakContentType.volume
                    : decodedData.type == "backlight"
                        ? SneakContentType.backlight
                        : decodedData.type == "mic"
                            ? SneakContentType.mic : SneakContentType.brightness

            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.numberStyle = .decimal
            let value = CGFloat((formatter.number(from: decodedData.value) ?? 0.0).floatValue)
            let icon = decodedData.icon

            print("Decoded: \(decodedData), Parsed value: \(value)")

            toggleSneakPeek(status: decodedData.show, type: contentType, value: value, icon: icon)

        } else {
            print("Failed to decode JSON data")
        }
    }

    // MARK: - Per-Screen Sneak Peek Management

    // Dictionary to hold sneak peek state for each screen UUID
    @Published var sneakPeekStates: [String: sneakPeek] = [:]
    
    // Dictionary to hold hide tasks for each screen UUID
    private var sneakPeekTasks: [String: Task<Void, Never>] = [:]
    private var interactingSystemControls: [String: SneakContentType] = [:]
    
    func toggleSneakPeek(
        status: Bool, type: SneakContentType, duration: TimeInterval = 1.5, value: CGFloat = 0,
        icon: String = "", accent: Color? = nil, targetScreenUUID: String? = nil
    ) {
        guard type == .music || Defaults[.osdReplacement] else { return }
        let screenUUIDs = targetScreenUUID.map { [$0] } ?? NSScreen.screens.compactMap(\.displayUUID)
        for uuid in screenUUIDs {
            let current = sneakPeekStates[uuid]
            if !status && current?.type != type { continue }
            if status && type == .music && current?.show == true && current?.type.isSystemControl == true {
                continue
            }

            withAnimation(StandardAnimations.interactive) {
                sneakPeekStates[uuid] = sneakPeek(
                    show: status, type: type, value: value, icon: icon, accent: accent, targetScreenUUID: uuid
                )
            }

            if status && interactingSystemControls[uuid] != type {
                interactingSystemControls[uuid] = nil
                scheduleSneakPeekHide(for: uuid, duration: duration)
            } else {
                sneakPeekTasks.removeValue(forKey: uuid)?.cancel()
                if !status { interactingSystemControls[uuid] = nil }
            }
        }

        if type == .mic {
            currentMicStatus = value == 1
        }
    }

     func applyOSDSources() {
        if NotchSpaceManager.shared.notchSpace.windows.isEmpty {
            BetterDisplayManager.shared.stopObserving()
            LunarManager.shared.stopListening()
            LunarManager.shared.configureLunarOSD(hide: false)
            MediaKeyInterceptor.shared.stop()
            return
        }

        guard Defaults[.osdReplacement] else {
            BetterDisplayManager.shared.stopObserving()
            LunarManager.shared.stopListening()
            LunarManager.shared.configureLunarOSD(hide: false)
            MediaKeyInterceptor.shared.stop()
            return
        }

        let brightness = Defaults[.osdBrightnessSource]
        let volume = Defaults[.osdVolumeSource]

        // Observe native volume changes even when the media-key tap cannot start.
        _ = VolumeManager.shared

        Task { @MainActor in
            await MediaKeyInterceptor.shared.start(promptIfNeeded: false)
        }
        // BetterDisplay is used when either brightness or volume is set to it
        if brightness == .betterDisplay || volume == .betterDisplay {
            BetterDisplayManager.shared.startObserving()
        } else {
            BetterDisplayManager.shared.stopObserving()
        }

        // Lunar only supports brightness; disable Lunar's OSD when we replace it, restore when we don't
        if brightness == .lunar {
            LunarManager.shared.configureLunarOSD(hide: true)
            LunarManager.shared.startListening()
        } else {
            LunarManager.shared.stopListening()
            LunarManager.shared.configureLunarOSD(hide: false)
        }
    }

    func shouldShowSneakPeek(on screenUUID: String?) -> Bool {
        guard let uuid = screenUUID else { return false }
        return sneakPeekStates[uuid]?.show == true
    }
    
    var isAnySneakPeekShowing: Bool {
        return sneakPeekStates.values.contains { $0.show }
    }
    
    // Helper to get state safely for binding/reading
    func sneakPeekState(for screenUUID: String?) -> sneakPeek {
        guard let uuid = screenUUID else { return sneakPeek() }
        return sneakPeekStates[uuid] ?? sneakPeek(targetScreenUUID: uuid)
    }
    
    // Helper to get binding for SwiftUI views
    func binding(for screenUUID: String?) -> Binding<sneakPeek> {
        Binding(
            get: { [weak self] in
                guard let self = self, let uuid = screenUUID else { return sneakPeek() }
                return self.sneakPeekStates[uuid] ?? sneakPeek(targetScreenUUID: uuid)
            },
            set: { [weak self] newValue in
                guard let self = self, let uuid = screenUUID else { return }
                self.sneakPeekStates[uuid] = newValue
            }
        )
    }

    func setSystemControlInteraction(_ isInteracting: Bool, type: SneakContentType, on screenUUID: String?) {
        guard let uuid = screenUUID, type.isSystemControl else { return }
        let isVisible = sneakPeekStates[uuid]?.show == true && sneakPeekStates[uuid]?.type == type

        if isInteracting {
            guard isVisible else { return }
            interactingSystemControls[uuid] = type
            sneakPeekTasks.removeValue(forKey: uuid)?.cancel()
        } else if interactingSystemControls[uuid] == type {
            interactingSystemControls[uuid] = nil
            if isVisible { scheduleSneakPeekHide(for: uuid, duration: 1.5) }
        }
    }

    private func scheduleSneakPeekHide(for screenUUID: String, duration: TimeInterval) {
        sneakPeekTasks[screenUUID]?.cancel()

        sneakPeekTasks[screenUUID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self = self, !Task.isCancelled else { return }
            
            withAnimation(StandardAnimations.interactive) {
                self.sneakPeekStates[screenUUID]?.show = false
            }
            self.sneakPeekTasks[screenUUID] = nil
        }
    }

    func toggleExpandingView(
        status: Bool,
        type: SneakContentType,
        value: CGFloat = 0,
        browser: BrowserType = .chromium,
        deviceName: String = "",
        deviceIdentifier: String? = nil,
        batteryStatus: BatteryStatusViewModel.LastStatus? = nil
    ) {
        if !status {
            guard expandingView.type == type else { return }
            showNextExpandedItem()
            return
        }

        let item = ExpandedItem(
            show: true, type: type, value: value, browser: browser,
            deviceName: deviceName, deviceIdentifier: deviceIdentifier, batteryStatus: batteryStatus
        )
        guard item.isEnabled else { return }

        if expandingView.show && expandingView.type != .music {
            guard type != .music else { return }

            if !expandingView.hasSameSource(as: item) {
                if let index = pendingExpandedItems.firstIndex(where: { $0.hasSameSource(as: item) }) {
                    pendingExpandedItems[index] = item
                } else {
                    pendingExpandedItems.append(item)
                }
                return
            }
        }

        presentExpandedItem(item)
    }

    private func showNextExpandedItem() {
        pendingExpandedItems.removeAll { !$0.isEnabled }
        if !pendingExpandedItems.isEmpty {
            presentExpandedItem(pendingExpandedItems.removeFirst())
        } else {
            expandingViewTask?.cancel()
            expandingViewTask = nil
            withAnimation(StandardAnimations.interactive) {
                expandingView.show = false
            }
        }
    }

    private func presentExpandedItem(_ item: ExpandedItem) {
        expandingViewTask?.cancel()
        withAnimation(StandardAnimations.interactive) {
            expandingView = item
        }

        let duration: TimeInterval = switch item.type {
        case .download: 2
        case .wifi: 2.5
        default: 3
        }
        expandingViewTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.showNextExpandedItem()
        }
    }

    private var expandingViewTask: Task<Void, Never>?
    private var pendingExpandedItems: [ExpandedItem] = []
    @Published private(set) var expandingView = ExpandedItem()

    func showEmpty() {
        currentView = .home
    }
}
