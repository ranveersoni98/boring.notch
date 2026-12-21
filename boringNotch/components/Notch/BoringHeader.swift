//
//  BoringHeader.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 04/08/24.
//

import Defaults
import SwiftUI
import IOKit.pwr_mgt

extension View {
    @ViewBuilder
    func notchGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(tint ?? .white.opacity(0.09), in: shape)
        }
    }

    @ViewBuilder
    func notchActionStyle() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

struct BoringHeader: View {
    @Environment(\.openSettings) private var openSettings
    var focused = false
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @Default(.systemActivityEnabled) private var systemActivityEnabled
    var body: some View {
        HStack(spacing: 0) {
            TabSelectionView()
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)

            if vm.hasNotch {
                Color.clear.frame(width: vm.closedNotchSize.width + 8)
            }

            trailingControls
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(.headline, design: .rounded))
        .foregroundStyle(.white)
        .onChange(of: systemActivityEnabled) { _, enabled in
            guard !enabled, coordinator.currentView == .systemActivity else { return }
            withAnimation(.smooth) {
                coordinator.currentView = .home
            }
        }
    }

    @ViewBuilder
    private var trailingControls: some View {
        let peek = coordinator.sneakPeekState(for: vm.screenUUID)
        let event = coordinator.expandingView
        if !vm.isHeaderPopoverActive && peek.show && peek.type.isSystemControl && Defaults[.showOpenNotchOSD] {
            let binding = coordinator.binding(for: vm.screenUUID)
            OpenNotchOSD(type: binding.type, value: binding.value, icon: binding.icon, accent: binding.accent)
                .frame(width: 146)
                .transition(.opacity)
        } else if !vm.isHeaderPopoverActive && event.show && event.isDeviceActivity && event.isEnabled {
            NotchDeviceActivityView(event: event, compact: true)
                .frame(maxWidth: 180)
                .transition(.opacity)
        } else {
            HStack(spacing: focused ? 2 : 4) {
                if focused {
                    Image(systemName: "moon.fill")
                        .foregroundStyle(.indigo)
                        .accessibilityLabel("Focus")
                }
                KeepAwakeControl()

                if Defaults[.showMirror] {
                    Button {
                        vm.toggleCameraPreview()
                    } label: {
                        Image(systemName: "web.camera")
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Camera")
                }
                if Defaults[.settingsIconInNotch] {
                    Button {
                        DispatchQueue.main.async {
                            openSettings()
                        }
                    } label: {
                        Image(systemName: "gear")
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                }
                if Defaults[.showBatteryIndicator] {
                    BoringBatteryView(
                        batteryWidth: 30,
                        isCharging: batteryModel.isCharging,
                        isInLowPowerMode: batteryModel.isInLowPowerMode,
                        isPluggedIn: batteryModel.isPluggedIn,
                        levelBattery: batteryModel.levelBattery,
                        maxCapacity: batteryModel.maxCapacity,
                        timeToFullCharge: batteryModel.timeToFullCharge,
                        timeToDischarge: batteryModel.timeToDischarge,
                        maxAdapterWatts: batteryModel.maxAdapterWatts,
                        isForNotification: false
                    )
                    .fixedSize()
                }
            }
        }
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel())
}


/// Holds a process-scoped power assertion; macOS releases it if the app exits.
@MainActor
final class KeepAwakeManager: ObservableObject {
    static let shared = KeepAwakeManager()
    @Published private(set) var isActive = false
    @Published private(set) var endDate: Date?
    @Published private(set) var errorMessage: String?
    private var assertionID: IOPMAssertionID = 0
    private var expiryTask: Task<Void, Never>?

    func start(minutes: Int?) {
        if !isActive {
            var identifier: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Keep Awake enabled in Boring Notch" as CFString,
                &identifier
            )
            guard result == kIOReturnSuccess else {
                errorMessage = "Could not enable Keep Awake. Please try again."
                return
            }
            assertionID = identifier
            isActive = true
        }
        errorMessage = nil
        expiryTask?.cancel()
        endDate = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        if let endDate {
            expiryTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(max(0, endDate.timeIntervalSinceNow)))
                } catch { return }
                self?.stop()
            }
        }
    }

    func stop() {
        expiryTask?.cancel()
        expiryTask = nil
        guard isActive else { return }
        let result = IOPMAssertionRelease(assertionID)
        guard result == kIOReturnSuccess else {
            errorMessage = "Could not turn off Keep Awake. Please try again."
            return
        }
        assertionID = 0
        isActive = false
        endDate = nil
        errorMessage = nil
    }
}

struct KeepAwakeControl: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var manager = KeepAwakeManager.shared
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: manager.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                .foregroundStyle(manager.isActive ? Color.orange : Color.white)
                .frame(width: 28, height: 28)
                .notchGlass(in: Circle(), tint: manager.isActive ? .orange.opacity(0.22) : nil, interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(manager.isActive ? "Keep Awake is on" : "Keep Awake")
        .accessibilityLabel(manager.isActive ? "Keep Awake, on" : "Keep Awake, off")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Keep Awake", systemImage: "cup.and.saucer.fill")
                        .font(.headline)
                    Spacer()
                    if manager.isActive {
                        Button("Turn Off") {
                            manager.stop()
                            isPresented = manager.errorMessage != nil
                        }
                        .notchActionStyle()
                    }
                }
                if manager.isActive {
                    if let endDate = manager.endDate {
                        Text("Awake until \(endDate.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text("Awake until you turn it off or quit")
                    }
                }
                HStack(spacing: 6) {
                    Button("15 min") { start(minutes: 15) }
                    Button("30 min") { start(minutes: 30) }
                    Button("1 hour") { start(minutes: 60) }
                }
                .notchActionStyle()
                Button {
                    start(minutes: nil)
                } label: {
                    Label("Keep Awake Indefinitely", systemImage: "infinity")
                        .frame(maxWidth: .infinity)
                }
                .notchActionStyle()
                if let error = manager.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text("Display can sleep. Closing the lid still sleeps your Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 236, alignment: .leading)
            .fixedSize(horizontal: true, vertical: true)
            .padding(16)
        }
        .onChange(of: isPresented) { _, presented in
            vm.isKeepAwakePopoverActive = presented
        }
    }

    private func start(minutes: Int?) {
        manager.start(minutes: minutes)
        isPresented = manager.errorMessage != nil
    }
}
