//
//  VolumeManager.swift
//  boringNotch
//
//  Created by JeanLouis on 22/08/2025.
//

import Combine
import CoreAudio
import Defaults
import Foundation

final class VolumeManager: ObservableObject {
    static let shared = VolumeManager()

    @Published private(set) var rawVolume: Float = 0
    @Published private(set) var isMuted = false
    @Published private(set) var canChangeVolume = false

    private var didInitialFetch = false
    private var observedDeviceID = kAudioObjectUnknown
    private var deviceListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private let step: Float = 1.0 / 16.0
    private let volumeElements: [AudioObjectPropertyElement] = [kAudioObjectPropertyElementMain, 1, 2, 3, 4]

    // Some outputs have no writable mute property. Preserve the level while muted.
    private var softwareMute: (deviceID: AudioObjectID, previousVolume: Float)?

    private init() {
        setupAudioListener()
        fetchCurrentVolume()
    }

    var usesExternalVolumeControl: Bool {
        Defaults[.osdVolumeSource] == .betterDisplay && BetterDisplayManager.shared.isBetterDisplayAvailable
    }

    var displayedVolume: Float { isMuted ? 0 : rawVolume }

    @MainActor func increase(stepDivisor: Float = 1.0) {
        adjust(by: step / max(stepDivisor, 0.25))
    }

    @MainActor func decrease(stepDivisor: Float = 1.0) {
        adjust(by: -step / max(stepDivisor, 0.25))
    }

    @MainActor private func adjust(by delta: Float) {
        let deviceID = systemOutputDeviceID()
        guard let current = readVolume(deviceID) else { return }

        let muted = isMuted(deviceID)
        if muted && delta < 0 {
            publishCurrentVolume(deviceID, showOSD: true)
            return
        }

        let base = softwareMute?.deviceID == deviceID ? softwareMute?.previousVolume ?? current : current
        setAbsolute(base + delta, on: deviceID)
    }

    @MainActor func toggleMuteAction() {
        let deviceID = systemOutputDeviceID()
        let muted = isMuted(deviceID)

        if let softwareMute, softwareMute.deviceID == deviceID {
            if writeVolume(softwareMute.previousVolume, deviceID) {
                self.softwareMute = nil
            }
        } else if !setHardwareMute(!muted, deviceID), !muted,
                  let current = readVolume(deviceID), current > 0,
                  writeVolume(0, deviceID) {
            softwareMute = (deviceID, current)
        }

        publishCurrentVolume(deviceID, showOSD: true)
    }

    @MainActor func setAbsolute(_ value: Float) {
        setAbsolute(value, on: systemOutputDeviceID())
    }

    @MainActor private func setAbsolute(_ value: Float, on deviceID: AudioObjectID) {
        let target = min(max(value, 0), 1)
        guard writeVolume(target, deviceID) else {
            publishCurrentVolume(deviceID, showOSD: true)
            return
        }

        if target > 0 {
            if softwareMute?.deviceID == deviceID { softwareMute = nil }
            if readScalar(deviceID, address: muteAddress, as: UInt32.self) == 1 {
                _ = setHardwareMute(false, deviceID)
            }
        }

        publishCurrentVolume(deviceID, showOSD: true)
    }

    // MARK: - CoreAudio

    private func systemOutputDeviceID() -> AudioObjectID {
        let address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return readScalar(AudioObjectID(kAudioObjectSystemObject), address: address, as: AudioObjectID.self)
            ?? kAudioObjectUnknown
    }

    private func fetchCurrentVolume() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.publishCurrentVolume(self.systemOutputDeviceID(), showOSD: false)
        }
    }

    @MainActor private func publishCurrentVolume(_ deviceID: AudioObjectID, showOSD: Bool) {
        let volume = readVolume(deviceID)
        let muted = isMuted(deviceID)
        let changed = volume.map { abs(rawVolume - $0) > 0.005 } == true || isMuted != muted
        let shouldShow = showOSD || (didInitialFetch && changed && !usesExternalVolumeControl)

        if let volume, volume != rawVolume { rawVolume = volume }
        if muted != isMuted { isMuted = muted }
        didInitialFetch = true

        if shouldShow, volume != nil {
            BoringViewCoordinator.shared.toggleSneakPeek(
                status: true, type: .volume, value: CGFloat(displayedVolume)
            )
        }
    }

    private func setupAudioListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.attachDeviceListeners()
            self.fetchCurrentVolume()
        }
        defaultDeviceListener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        attachDeviceListeners()
    }

    private func attachDeviceListeners() {
        for (var address, listener) in deviceListeners {
            AudioObjectRemovePropertyListenerBlock(observedDeviceID, &address, .main, listener)
        }
        deviceListeners.removeAll()
        observedDeviceID = systemOutputDeviceID()

        let volumeAddresses = volumeElements.map(volumeAddress)
        let adjustable = volumeAddresses.contains { isSettable(observedDeviceID, address: $0) }
        if canChangeVolume != adjustable { canChangeVolume = adjustable }
        guard observedDeviceID != kAudioObjectUnknown else { return }

        for var address in volumeAddresses + [muteAddress] {
            guard AudioObjectHasProperty(observedDeviceID, &address) else { continue }
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.fetchCurrentVolume()
            }
            if AudioObjectAddPropertyListenerBlock(observedDeviceID, &address, .main, listener) == noErr {
                deviceListeners.append((address, listener))
            }
        }
    }

    private func volumeAddress(_ element: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
    }

    private var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private func readVolume(_ deviceID: AudioObjectID) -> Float? {
        if let main = readScalar(deviceID, address: volumeAddress(kAudioObjectPropertyElementMain), as: Float.self) {
            return min(max(main, 0), 1)
        }

        let channels = volumeElements.dropFirst().compactMap {
            readScalar(deviceID, address: volumeAddress($0), as: Float.self)
        }
        guard !channels.isEmpty else { return nil }
        return min(max(channels.reduce(0, +) / Float(channels.count), 0), 1)
    }

    private func writeVolume(_ value: Float, _ deviceID: AudioObjectID) -> Bool {
        if writeScalar(value, deviceID, address: volumeAddress(kAudioObjectPropertyElementMain)) {
            return true
        }

        var didWrite = false
        for element in volumeElements.dropFirst() {
            if writeScalar(value, deviceID, address: volumeAddress(element)) { didWrite = true }
        }
        return didWrite
    }

    private func isMuted(_ deviceID: AudioObjectID) -> Bool {
        softwareMute?.deviceID == deviceID || readScalar(deviceID, address: muteAddress, as: UInt32.self) == 1
    }

    private func setHardwareMute(_ muted: Bool, _ deviceID: AudioObjectID) -> Bool {
        writeScalar(UInt32(muted ? 1 : 0), deviceID, address: muteAddress)
    }

    private func isSettable(_ deviceID: AudioObjectID, address: AudioObjectPropertyAddress) -> Bool {
        guard deviceID != kAudioObjectUnknown else { return false }
        var address = address
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr && settable.boolValue
    }

    private func readScalar<T: AdditiveArithmetic>(
        _ deviceID: AudioObjectID, address: AudioObjectPropertyAddress, as type: T.Type
    ) -> T? {
        guard deviceID != kAudioObjectUnknown else { return nil }
        var address = address
        var value = T.zero
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) { bytes in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, bytes.baseAddress!)
        }
        return status == noErr && size == UInt32(MemoryLayout<T>.size) ? value : nil
    }

    private func writeScalar<T>(_ value: T, _ deviceID: AudioObjectID, address: AudioObjectPropertyAddress) -> Bool {
        guard isSettable(deviceID, address: address) else { return false }
        var address = address
        return withUnsafeBytes(of: value) { data in
            AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(data.count), data.baseAddress!) == noErr
        }
    }
}
