//
//  NowPlayingController.swift
//  boringNotch
//
//  Created by Alexander on 2025-03-29.
//

import AppKit
import Combine
import Foundation

final class NowPlayingController: ObservableObject, MediaControllerProtocol {
    @MainActor
    func updatePlaybackInfo() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let revision = streamRevision
        if let payload = await readSnapshot(), streamRevision == revision {
            apply(payload, isDiff: false)
        }
        await fetchFavoriteStateIfSupported()
    }

    // MARK: - Properties
    @Published private(set) var playbackState = PlaybackState(
        bundleIdentifier: "", title: "", artist: "", album: ""
    )

    var playbackStatePublisher: AnyPublisher<PlaybackState, Never> {
        $playbackState.eraseToAnyPublisher()
    }

    var supportsVolumeControl: Bool {
        let bundleID = playbackState.bundleIdentifier
        return bundleID == "com.apple.Music" || bundleID == "com.spotify.client"
    }

    var supportsFavorite: Bool {
        let bundleID = playbackState.bundleIdentifier
        return bundleID == "com.apple.Music"
    }

    @MainActor
    func setFavorite(_ favorite: Bool) async {
        let bundleID = playbackState.bundleIdentifier
        
        if bundleID == "com.apple.Music" {
            let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
            if !runningApps.isEmpty {
                let script = """
                tell application "Music"
                    try
                        set favorited of current track to \(favorite ? "true" : "false")
                    end try
                end tell
                """
                try? await AppleScriptHelper.executeVoid(script)
            }
        }
        
        // Update the favorite state locally and fetch updated info
        try? await Task.sleep(for: .milliseconds(150))
        await updatePlaybackInfo()
    }

    // MARK: - Media Remote Functions
    private let mediaRemoteBundle: CFBundle
    private let MRMediaRemoteSendCommandFunction: @convention(c) (Int, AnyObject?) -> Void
    private let MRMediaRemoteSetElapsedTimeFunction: @convention(c) (Double) -> Void
    private let MRMediaRemoteSetShuffleModeFunction: @convention(c) (Int) -> Void
    private let MRMediaRemoteSetRepeatModeFunction: @convention(c) (Int) -> Void

    private let adapterArguments: [String]
    private var streamTask: Task<Void, Never>?
    private var streamRevision: UInt64 = 0
    private var isRefreshing = false
    private var contentItemIdentifier: String?

    // MARK: - Initialization
    init?() {
        guard
            let scriptURL = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl"),
            let frameworkPath = Bundle.main.privateFrameworksPath?.appending("/MediaRemoteAdapter.framework"),
            let bundle = CFBundleCreate(
                kCFAllocatorDefault,
                NSURL(fileURLWithPath: "/System/Library/PrivateFrameworks/MediaRemote.framework")),
            let MRMediaRemoteSendCommandPointer = CFBundleGetFunctionPointerForName(
                bundle, "MRMediaRemoteSendCommand" as CFString),
            let MRMediaRemoteSetElapsedTimePointer = CFBundleGetFunctionPointerForName(
                bundle, "MRMediaRemoteSetElapsedTime" as CFString),
            let MRMediaRemoteSetShuffleModePointer = CFBundleGetFunctionPointerForName(
                bundle, "MRMediaRemoteSetShuffleMode" as CFString),
            let MRMediaRemoteSetRepeatModePointer = CFBundleGetFunctionPointerForName(
                bundle, "MRMediaRemoteSetRepeatMode" as CFString)
            
        else { return nil }

        adapterArguments = [scriptURL.path, frameworkPath]
        mediaRemoteBundle = bundle
        MRMediaRemoteSendCommandFunction = unsafeBitCast(
            MRMediaRemoteSendCommandPointer, to: (@convention(c) (Int, AnyObject?) -> Void).self)
        MRMediaRemoteSetElapsedTimeFunction = unsafeBitCast(
            MRMediaRemoteSetElapsedTimePointer, to: (@convention(c) (Double) -> Void).self)
        MRMediaRemoteSetShuffleModeFunction = unsafeBitCast(
            MRMediaRemoteSetShuffleModePointer, to: (@convention(c) (Int) -> Void).self)
        MRMediaRemoteSetRepeatModeFunction = unsafeBitCast(
            MRMediaRemoteSetRepeatModePointer, to: (@convention(c) (Int) -> Void).self)

        streamTask = Task { @MainActor [weak self, adapterArguments] in
            while !Task.isCancelled {
                do {
                    let (process, chunks) = try Self.launchAdapter(adapterArguments + ["stream"])
                    defer { if process.isRunning { process.terminate() } }

                    let decoder = JSONDecoder()
                    var buffer = Data()
                    for await chunk in chunks {
                        buffer.append(chunk)
                        while let newline = buffer.firstIndex(of: 0x0A) {
                            let line = buffer.prefix(upTo: newline)
                            buffer.removeSubrange(...newline)
                            guard let update = try? decoder.decode(NowPlayingUpdate.self, from: line) else {
                                continue
                            }
                            guard let self else { return }
                            self.streamRevision &+= 1
                            self.apply(update.payload, isDiff: update.diff == true)
                        }
                    }
                } catch {
                    NSLog("Could not start the Now Playing stream: %@", error.localizedDescription)
                }

                // A new stream starts with a full update after an unexpected exit.
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    deinit {
        streamTask?.cancel()
    }

    // MARK: - Protocol Implementation
    func play() async {
        MRMediaRemoteSendCommandFunction(0, nil)
    }

    func pause() async {
        MRMediaRemoteSendCommandFunction(1, nil)
    }

    func togglePlay() async {
        MRMediaRemoteSendCommandFunction(2, nil)
    }

    func nextTrack() async {
        MRMediaRemoteSendCommandFunction(4, nil)
    }

    func previousTrack() async {
        MRMediaRemoteSendCommandFunction(5, nil)
    }

    func seek(to time: Double) async {
        MRMediaRemoteSetElapsedTimeFunction(time)
    }

    func isActive() -> Bool {
        return true
    }
    
    @MainActor
    func toggleShuffle() async {
        // MRMediaRemoteSendCommandFunction(6, nil)
        MRMediaRemoteSetShuffleModeFunction(playbackState.isShuffled ? 1 : 3)
        playbackState.isShuffled.toggle()
    }
    
    @MainActor
    func toggleRepeat() async {
        // MRMediaRemoteSendCommandFunction(7, nil)
        let newRepeatMode = (playbackState.repeatMode == .off) ? 3 : (playbackState.repeatMode.rawValue - 1)
        playbackState.repeatMode = RepeatMode(rawValue: newRepeatMode) ?? .off
        MRMediaRemoteSetRepeatModeFunction(newRepeatMode)
    }
    
    @MainActor
    func setVolume(_ level: Double) async {
        // MediaRemote framework doesn't provide direct volume control for the active audio session
        // As a workaround, try to control the currently active music app directly
        let clampedLevel = max(0.0, min(1.0, level))
        let volumePercentage = Int(clampedLevel * 100)
        
        let bundleID = playbackState.bundleIdentifier
        if !bundleID.isEmpty {
            if bundleID == "com.apple.Music" {
                let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
                if !runningApps.isEmpty {
                    let script = "tell application \"Music\" to set sound volume to \(volumePercentage)"
                    try? await AppleScriptHelper.executeVoid(script)
                }
            } else if bundleID == "com.spotify.client" {
                let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client")
                if !runningApps.isEmpty {
                    let script = "tell application \"Spotify\" to set sound volume to \(volumePercentage)"
                    try? await AppleScriptHelper.executeVoid(script)
                }
            }
        }
        
        if playbackState.bundleIdentifier == bundleID {
            playbackState.volume = clampedLevel
        }
    }
    
    // MARK: - Adapter process
    private static func launchAdapter(_ arguments: [String]) throws -> (Process, AsyncStream<Data>) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = arguments
        process.standardOutput = pipe
        try process.run()

        let handle = pipe.fileHandleForReading
        let chunks = AsyncStream<Data> { continuation in
            continuation.onTermination = { _ in handle.readabilityHandler = nil }
            handle.readabilityHandler = { handle in
                let bytes = handle.availableData
                if bytes.isEmpty {
                    continuation.finish()
                } else {
                    continuation.yield(bytes)
                }
            }
        }
        return (process, chunks)
    }

    @MainActor
    private func readSnapshot() async -> NowPlayingPayload? {
        guard let (process, chunks) = try? Self.launchAdapter(adapterArguments + ["get"]) else { return nil }
        let timeout = Task {
            do {
                try await Task.sleep(for: .seconds(3))
                if process.isRunning { process.terminate() }
            } catch {}
        }
        defer {
            timeout.cancel()
            if Task.isCancelled, process.isRunning { process.terminate() }
        }

        var data = Data()
        for await chunk in chunks { data.append(chunk) }
        guard !Task.isCancelled else { return nil }
        return try? JSONDecoder().decode(NowPlayingPayload.self, from: data)
    }

    // MARK: - Update Methods
    @MainActor
    private func apply(_ payload: NowPlayingPayload, isDiff: Bool) {
        let previous = playbackState
        let sourceBundleID = payload.bundleIdentifier
        let previousCaptureIDs = previous.effectiveAudioCaptureBundleIdentifiers
        let isSameRawSource = sourceBundleID.map { previousCaptureIDs.contains($0) } ?? true
        let bundleID = payload.parentApplicationBundleIdentifier
            ?? (isDiff && isSameRawSource ? previous.bundleIdentifier : sourceBundleID ?? "")
        let sameSource = bundleID == previous.bundleIdentifier && isSameRawSource
        let appliesToPrevious = isDiff && sameSource

        var updated = appliesToPrevious ? previous : PlaybackState(
            bundleIdentifier: bundleID, title: "", artist: "", album: ""
        )
        if let sourceBundleID {
            updated.audioCaptureBundleIdentifiers = [sourceBundleID].normalizedBundleIdentifiers
        }
        updated.title = payload.title ?? updated.title
        updated.artist = payload.artist ?? updated.artist
        updated.album = payload.album ?? updated.album
        updated.duration = payload.duration ?? updated.duration
        updated.isPlaying = payload.playing
            ?? payload.playbackRate.map { $0 != 0 }
            ?? updated.isPlaying

        let sameTrack: Bool
        if let itemID = payload.contentItemIdentifier, let oldItemID = contentItemIdentifier {
            sameTrack = sameSource && itemID == oldItemID
        } else {
            sameTrack = sameSource
                && previous.title == updated.title
                && previous.artist == updated.artist
                && previous.album == updated.album
        }
        contentItemIdentifier = payload.contentItemIdentifier ?? (sameTrack ? contentItemIdentifier : nil)

        let now = Date()
        let payloadDate = payload.timestamp.flatMap { timestamp in
            try? Date(timestamp, strategy: .iso8601)
        }
        if let time = payload.elapsedTime {
            updated.currentTime = max(0, time)
            updated.lastUpdated = payloadDate ?? now
        } else if !sameTrack {
            updated.currentTime = 0
            updated.lastUpdated = payloadDate ?? now
        } else if updated.isPlaying != previous.isPlaying || payload.playbackRate != nil {
            let reference = payloadDate ?? now
            let elapsed = max(0, reference.timeIntervalSince(previous.lastUpdated))
            let progress = previous.isPlaying ? elapsed * previous.playbackRate : 0
            updated.currentTime = max(0, previous.currentTime + progress)
            if updated.duration > 0 { updated.currentTime = min(updated.currentTime, updated.duration) }
            updated.lastUpdated = reference
        } else {
            updated.currentTime = previous.currentTime
            updated.lastUpdated = previous.lastUpdated
        }
        updated.playbackRate = payload.playbackRate
            ?? (updated.isPlaying && previous.playbackRate == 0 ? 1 : updated.playbackRate)
        updated.artwork = payload.artworkData.flatMap {
            Data(base64Encoded: $0.trimmingCharacters(in: .whitespacesAndNewlines))
        } ?? (sameTrack ? previous.artwork : nil)
        updated.isShuffled = payload.shuffleMode.map { $0 != 1 } ?? updated.isShuffled
        updated.repeatMode = payload.repeatMode.flatMap(RepeatMode.init(rawValue:)) ?? updated.repeatMode
        updated.volume = payload.volume ?? (sameSource ? previous.volume : 0.5)
        updated.isFavorite = sameTrack && previous.isFavorite
        playbackState = updated
    }

    @MainActor
    private func fetchFavoriteStateIfSupported() async {
        let bundleID = playbackState.bundleIdentifier
        let trackTitle = playbackState.title
        let trackID = contentItemIdentifier
        guard bundleID == "com.apple.Music",
              !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            return
        }
        let script = """
        tell application "Music"
            try
                return favorited of current track
            on error
                return false
            end try
        end tell
        """
        if let result = try? await AppleScriptHelper.execute(script),
           playbackState.bundleIdentifier == bundleID,
           playbackState.title == trackTitle,
           contentItemIdentifier == trackID {
            playbackState.isFavorite = result.booleanValue
        }
    }
}

private struct NowPlayingUpdate: Decodable {
    let payload: NowPlayingPayload
    let diff: Bool?
}

private struct NowPlayingPayload: Decodable {
    let title: String?
    let artist: String?
    let album: String?
    let contentItemIdentifier: String?
    let duration: Double?
    let elapsedTime: Double?
    let shuffleMode: Int?
    let repeatMode: Int?
    let artworkData: String?
    let timestamp: String?
    let playbackRate: Double?
    let playing: Bool?
    let parentApplicationBundleIdentifier: String?
    let bundleIdentifier: String?
    let volume: Double?
}
