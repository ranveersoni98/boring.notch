//
//  ContentView.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan Goswami  on 02/08/24
//  Modified by Richard Kunkli on 24/08/2024.
//

import Combine
import Intents
import Defaults
import SwiftUI

@MainActor
struct ContentView: View {
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @Default(.adaptiveAlbumGlow) private var albumGlow
    @Default(.focusIndicator) private var focusIndicator
    @State private var hideCurrentTrack = false
    @State private var focused = false
    @State private var pointerInside = false
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false
    @State private var anyDropDebounceTask: Task<Void, Never>?

    @State private var gestureProgress: CGFloat = .zero
    @State private var horizontalMediaGestureTriggered = false
    @State private var horizontalMediaGestureFeedback: CGFloat = .zero
    @State private var isHoveringMusicArea = false
    @State private var isHoveringProcessList = false

    @State private var haptics: Bool = false

    @Namespace var albumArtNamespace

    @Default(.showNotHumanFace) var showNotHumanFace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum ClosedActivity: Hashable {
        case idle, face, music, track, battery, wifi, bluetooth, system(SneakContentType)
    }

    private var closedActivity: ClosedActivity {
        let peek = coordinator.sneakPeekState(for: vm.screenUUID)
        if peek.show && peek.type.isSystemControl { return .system(peek.type) }

        let event = coordinator.expandingView
        if event.show {
            switch event.type {
            case .battery where Defaults[.showPowerStatusNotifications]: return .battery
            case .wifi where Defaults[.showWiFiNotifications]: return .wifi
            case .bluetooth where Defaults[.showBluetoothNotifications]: return .bluetooth
            default: break
            }
        }

        guard !vm.hideOnClosed else { return .idle }
        if musicManager.hasTrack && !hideCurrentTrack {
            if (peek.show && peek.type == .music && Defaults[.sneakPeekStyles] == .standard)
                || (event.show && event.type == .music && Defaults[.sneakPeekStyles] == .inline) {
                return .track
            }
            if coordinator.musicLiveActivityEnabled && (musicManager.isPlaying || !musicManager.isPlayerIdle) {
                return .music
            }
        }
        return showNotHumanFace ? .face : .idle
    }

    private var glowColor: Color {
        guard albumGlow, musicManager.isPlaying,
              closedActivity == .music || closedActivity == .track ||
              (vm.notchState == .open && coordinator.currentView == .home) else { return .clear }
        return Color(nsColor: musicManager.avgColor).opacity(0.52)
    }

    @ViewBuilder private var statusBadge: some View {
        let lock = coordinator.lockSymbol
        let idle = closedActivity == .idle || closedActivity == .face
        if vm.notchState == .closed, !coordinator.helloAnimationRunning,
           !isNotchHeightZero, lock != nil || (focused && idle) {
            HStack(spacing: 0) {
                Color.clear.frame(width: accessoryGap + 20)
                Image(systemName: lock ?? "moon.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(lock == nil ? Color.indigo : .white)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 20)
            }
            .frame(width: accessoryGap + 72, height: compactBandHeight)
            .background(.black, in: NotchShape())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: lock)
        }
    }

    private var idleHeight: CGFloat {
        vm.hasNotch || isNotchHeightZero ? displayClosedNotchHeight : min(11, displayClosedNotchHeight)
    }

    private var compactBandHeight: CGFloat {
        vm.hasNotch ? max(displayClosedNotchHeight, vm.menuBarClearance) : max(24, displayClosedNotchHeight)
    }

    private var accessorySize: CGFloat {
        min(26, max(16, compactBandHeight - 12))
    }

    private var accessoryGap: CGFloat {
        vm.closedNotchSize.width + 8
    }

    // Leave the underlying window's top separator visible across its full width.
    private var deviceBandHeight: CGFloat { vm.menuBarClearance }

    private var isMenuBarAlert: Bool {
        guard vm.hasNotch, vm.notchState == .closed, !coordinator.helloAnimationRunning else { return false }
        switch closedActivity {
        case .battery, .wifi, .bluetooth: return true
        default: return false
        }
    }

    private var notchWidth: CGFloat {
        if vm.notchState == .open { return vm.notchSize.width }
        if coordinator.helloAnimationRunning { return max(260, vm.closedNotchSize.width) }

        let width: CGFloat
        switch closedActivity {
        case .idle: width = vm.closedNotchSize.width + 2 * topCornerRadius
        case .face, .music, .track: width = accessoryGap + 2 * (accessorySize + 16)
        case .battery, .wifi, .bluetooth: width = vm.hasNotch ? accessoryGap + 188 : 264
        case .system: width = Defaults[.inlineOSD] ? 270 : 322
        }
        return max(vm.closedNotchSize.width, width) + (isHovering ? 8 : 0)
    }

    private var detailRowHeight: CGFloat {
        Defaults[.inlineOSD] ? 30 : 38
    }

    private var detailRowTop: CGFloat {
        vm.hasNotch ? vm.menuBarClearance + 2 : 6
    }

    private var notchHeight: CGFloat {
        if coordinator.helloAnimationRunning { return detailRowTop + 80 + 12 }
        if vm.notchState == .open { return vm.notchSize.height }

        switch closedActivity {
        case .idle: return idleHeight + (isHovering && !isNotchHeightZero ? 4 : 0)
        case .face, .music: return compactBandHeight + (isHovering ? 4 : 0)
        case .track: return compactBandHeight + 40
        case .system: return detailRowTop + detailRowHeight + 10
        case .battery, .wifi, .bluetooth: return vm.hasNotch ? deviceBandHeight : 44
        }
    }

    private var isShowingSystemActivity: Bool {
        if case .system = closedActivity { return true }
        return false
    }

    private var activityTransition: AnyTransition {
        guard !reduceMotion, Defaults[.enableOpeningAnimation] else { return .identity }
        // Let the shell resize while the outgoing content clears quickly.
        let speed = max(0.1, Defaults[.animationSpeedMultiplier])
        return .asymmetric(
            insertion: .offset(y: -4).combined(with: .opacity),
            removal: .opacity.animation(.easeOut(duration: 0.11 / speed))
        )
    }

    // Use standardized animations from StandardAnimations enum
    private var animationSpring: Animation? { reduceMotion ? nil : StandardAnimations.activity }

    // MARK: - Corner Radius Scaling
    private var cornerRadiusScaleFactor: CGFloat? {
        guard Defaults[.cornerRadiusScaling] else { return nil }
        let effectiveHeight = displayClosedNotchHeight
        guard effectiveHeight > 0 else { return nil }
        return effectiveHeight / 38.0
    }
    
    private var topCornerRadius: CGFloat {
        // If the notch is open, return the opened radius.
        if vm.notchState == .open {
            return cornerRadiusInsets.opened.top
        }

        // For the closed notch, scale if enabled
        let baseClosedTop = cornerRadiusInsets.closed.top
        guard let scaleFactor = cornerRadiusScaleFactor else {
            return displayClosedNotchHeight > 0 ? baseClosedTop : 0
        }
        return max(0, baseClosedTop * scaleFactor)
    }

    private var currentNotchShape: NotchShape {
        // Scale bottom corner radius for closed notch shape when scaling is enabled.
        let baseClosedBottom = cornerRadiusInsets.closed.bottom
        let bottomCorner: CGFloat

        if vm.notchState == .open {
            bottomCorner = cornerRadiusInsets.opened.bottom
        } else if let scaleFactor = cornerRadiusScaleFactor {
            bottomCorner = max(0, baseClosedBottom * scaleFactor)
        } else {
            bottomCorner = displayClosedNotchHeight > 0 ? baseClosedBottom : 0
        }

        return NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCorner
        )
    }

    // If the closed notch height is 0 (any display/setting), display a 10pt nearly-invisible notch
    // instead of fully hiding it. This preserves layout while avoiding visual artifacts.
    private var isNotchHeightZero: Bool { vm.effectiveClosedNotchHeight == 0 }

    private var displayClosedNotchHeight: CGFloat { isNotchHeightZero ? 10 : vm.effectiveClosedNotchHeight }

    var body: some View {
        // Calculate scale based on gesture progress only
        let gestureScale: CGFloat = {
            guard !reduceMotion, gestureProgress != 0 else { return 1.0 }
            let pull = min(1, max(-1, gestureProgress / 20))
            return 1 + 0.06 * pull
        }()
        
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout()
                    .frame(width: notchWidth, height: notchHeight, alignment: .top)
                    .background(.black)
                    .clipShape(currentNotchShape)
                    .shadow(color: glowColor, radius: 7, y: 4)
                    .contentShape(Rectangle())
                    .shadow(
                        color: Defaults[.enableShadow] && !isMenuBarAlert
                            && (vm.notchState == .open || isHovering || closedActivity != .idle)
                            ? .black.opacity(0.65) : .clear,
                        radius: 6, y: 3
                    )
                    .opacity(isNotchHeightZero && vm.notchState == .closed && closedActivity == .idle ? 0.01 : 1)

                mainLayout
                    .animation(reduceMotion ? nil : animationSpring, value: closedActivity)
                    .animation(reduceMotion ? nil : (vm.notchState == .open ? StandardAnimations.open : StandardAnimations.close), value: vm.notchState)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active:
                            updatePointer(vm.notchState == .open || pointerOverClosedNotch)
                        case .ended:
                            updatePointer(false)
                        }
                    }
                    .onTapGesture {
                        guard vm.notchState == .closed else { return }
                        if closedActivity == .music || closedActivity == .track {
                            coordinator.currentView = .home
                        }
                        doOpen()
                    }
                    .conditionalModifier(Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .down) { translation, phase in
                                handleDownGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(Defaults[.closeGestureEnabled] && Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .up) { translation, phase in
                                handleUpGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(Defaults[.enableHorizontalMediaGestures] && Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .left) { translation, phase in
                                handleNextTrackGesture(translation: translation, phase: phase)
                            }
                            .panGesture(direction: .right) { translation, phase in
                                handlePreviousTrackGesture(translation: translation, phase: phase)
                            }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .sharingDidFinish)) { _ in
                        if vm.notchState == .open && !isHovering && !vm.isHeaderPopoverActive {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if self.vm.notchState == .open && !self.isHovering && !self.vm.isHeaderPopoverActive && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .onChange(of: vm.notchState) { _, newState in
                        if newState == .closed {
                            hoverTask?.cancel()
                            pointerInside = pointerOverClosedNotch
                            if isHovering {
                                withAnimation {
                                    isHovering = false
                                }
                            }
                            if let window = NSApp.keyWindow, window is BoringNotchSkyLightWindow {
                                window.resignKey()
                            }
                        }
                    }
                    .onChange(of: vm.isHeaderPopoverActive) {
                        if !vm.isHeaderPopoverActive && !isHovering && vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if !self.vm.isHeaderPopoverActive && !self.isHovering && self.vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .sensoryFeedback(.alignment, trigger: haptics)
                    .contextMenu {
                        if vm.notchState == .closed {
                            let event = coordinator.expandingView
                            if event.show && event.isDeviceActivity && event.isEnabled && !isShowingSystemActivity {
                                Button("Hide Live Activity") {
                                    guard coordinator.expandingView.show,
                                          coordinator.expandingView.hasSameSource(as: event) else { return }
                                    coordinator.toggleExpandingView(status: false, type: event.type)
                                }
                            } else if closedActivity == .music || closedActivity == .track {
                                Button("Hide Current Track") { hideCurrentTrack = true }
                            } else if hideCurrentTrack {
                                Button("Show Current Track") { hideCurrentTrack = false }
                            }
                        }
                        Button("Settings") {
                            DispatchQueue.main.async {
                                openSettings()
                            }
                        }
                        .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
                    }
                    .overlay {
                        ChargingEdge(shape: currentNotchShape)
                            .clipped()
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .top) {
                        statusBadge
                            .allowsHitTesting(false)
                    }
                if vm.chinHeight > 0 && closedActivity == .idle {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: vm.closedNotchSize.width, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.all)
        .compositingGroup()
        .scaleEffect(
            x: 1 + (gestureScale - 1) * 0.45,
            y: gestureScale,
            anchor: .top
        )
        .background(dragDetector)
        .task(id: focusIndicator) {
            focused = false
            guard focusIndicator else { return }
            let center = INFocusStatusCenter.default
            while !Task.isCancelled {
                focused = center.authorizationStatus == .authorized && center.focusStatus.isFocused == true
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
            }
        }
        .onChange(of: musicManager.songTitle) { hideCurrentTrack = false }
        .onChange(of: musicManager.artistName) { hideCurrentTrack = false }
        .onChange(of: albumGlow) { _, enabled in
            if enabled { musicManager.calculateAverageColor() }
        }
        .preferredColorScheme(.dark)
        .environmentObject(vm)
        .onChange(of: vm.anyDropZoneTargeting) { _, isTargeted in
            anyDropDebounceTask?.cancel()

            if isTargeted {
                if Defaults[.boringShelf] && vm.notchState == .closed {
                    if doOpen() {
                        coordinator.currentView = .shelf
                    }
                }
                return
            }

            anyDropDebounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }

                if vm.dropEvent {
                    vm.dropEvent = false
                    return
                }

                vm.dropEvent = false
                if !SharingStateManager.shared.preventNotchClose {
                    vm.close()
                }
            }
        }
    }

    @ViewBuilder
    private func NotchLayout() -> some View {
        Group {
            if coordinator.helloAnimationRunning {
                HelloAnimation(onFinish: { vm.closeHello() })
                    .frame(height: 80)
                    .padding(.top, detailRowTop)
                    .padding(.bottom, 12)
            } else if vm.notchState == .open {
                VStack(spacing: 8) {
                    BoringHeader(focused: focused)
                        .frame(height: max(34, vm.menuBarClearance))
                    switch coordinator.currentView {
                    case .home:
                        NotchHomeView(
                            albumArtNamespace: albumArtNamespace,
                            horizontalMediaGestureFeedback: horizontalMediaGestureFeedback,
                            isHoveringMusicArea: $isHoveringMusicArea
                        )
                    case .shelf:
                        ShelfView()
                    case .systemActivity:
                        SystemActivityView(isHoveringProcessList: $isHoveringProcessList)
                    case .todos:
                        TodoView()
                    }
                }
                .padding(.horizontal, 31)
                .padding(.bottom, 12)
                .frame(height: vm.notchSize.height, alignment: .top)
                .opacity(reduceMotion ? 1 : 1 - min(abs(gestureProgress) * 0.006, 0.12))
                .transition(activityTransition)
            } else {
                switch closedActivity {
                case .idle:
                    Color.clear
                case .face:
                    HStack(spacing: 0) {
                        Color.clear.frame(width: accessoryGap + accessorySize)
                        MinimalFaceFeatures(height: accessorySize, width: accessorySize)
                    }
                    .frame(height: compactBandHeight)
                    .transition(activityTransition)
                case .music, .track:
                    musicLiveActivity(showTrack: closedActivity == .track)
                        .transition(activityTransition)
                case .battery, .wifi, .bluetooth:
                    NotchDeviceActivityView(
                        event: coordinator.expandingView,
                        cameraGap: vm.hasNotch ? accessoryGap : 0,
                        bandHeight: deviceBandHeight
                    )
                    .id(closedActivity)
                    .transition(activityTransition)
                case .system:
                    detailRow
                        .frame(height: detailRowHeight)
                        .id(closedActivity)
                        .transition(activityTransition)
                        .padding(.horizontal, 16)
                        .padding(.top, detailRowTop)
                        .padding(.bottom, 10)
                }
            }
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $vm.generalDropTargeting))
    }

    @ViewBuilder
    private var detailRow: some View {
        let peek = coordinator.binding(for: vm.screenUUID)
        OpenNotchOSD(
            type: peek.type,
            value: peek.value,
            icon: peek.icon,
            accent: peek.accent,
            compact: Defaults[.inlineOSD],
            isClosedActivity: true
        )
    }

    private func musicLiveActivity(showTrack: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Image(nsImage: musicManager.albumArt)
                    .resizable()
                    .scaledToFill()
                    .frame(width: accessorySize, height: accessorySize)
                    .clipShape(RoundedRectangle(cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed))
                    .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace, isSource: vm.notchState == .closed)
                    .accessibilityHidden(true)

                Color.clear.frame(width: accessoryGap)

                AudioSpectrumView(
                    isPlaying: musicManager.isPlaying,
                    tintColor: Defaults[.coloredSpectrogram]
                        ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.5)
                        : Color.gray
                )
                .frame(width: 18, height: 12)
                .frame(width: accessorySize)
                .accessibilityHidden(true)
            }
            .frame(height: compactBandHeight)
            .accessibilityLabel(Text(musicManager.displaySongTitle))

            if showTrack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(musicManager.displaySongTitle)
                        .font(.system(size: 12, weight: .semibold))
                    if !musicManager.artistName.isEmpty {
                        Text(musicManager.artistName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .frame(height: 30)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    var dragDetector: some View {
        if Defaults[.boringShelf] && vm.notchState == .closed {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $vm.dragDetectorTargeting) { providers in
            vm.dropEvent = true
            ShelfStateViewModel.shared.load(providers)
            return true
        }
        } else {
            EmptyView()
        }
    }

    @discardableResult
    private func doOpen() -> Bool {
        var didOpen = false
        withAnimation(reduceMotion ? nil : StandardAnimations.open) {
            didOpen = vm.open()
        }
        return didOpen
    }

    // MARK: - Hover Management

    // Keep the activation area independent of accessories and the closing animation.
    private var pointerOverClosedNotch: Bool {
        guard let screen = vm.screenUUID.flatMap({ NSScreen.screen(withUUID: $0) }) ?? NSScreen.main else {
            return false
        }
        let frame = screen.frame
        let point = NSEvent.mouseLocation
        let depth = frame.maxY - point.y
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return depth >= 0 && depth < screen.safeAreaInsets.top
                && point.x >= frame.minX + left.width && point.x < frame.maxX - right.width
        }
        return depth >= 0 && depth < idleHeight
            && abs(point.x - frame.midX) < vm.closedNotchSize.width / 2
    }

    private func updatePointer(_ hovering: Bool) {
        guard pointerInside != hovering else { return }
        pointerInside = hovering
        handleHover(hovering)
    }

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        hoverTask?.cancel()
        
        if hovering {
            withAnimation(animationSpring) {
                isHovering = true
            }
            
            if vm.notchState == .closed && Defaults[.enableHaptics] {
                haptics.toggle()
            }
            
            guard vm.notchState == .closed,
                  !isShowingSystemActivity,
                  Defaults[.openNotchOnHover] else { return }
            
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    guard self.vm.notchState == .closed,
                          self.isHovering, self.pointerOverClosedNotch,
                          !self.isShowingSystemActivity else { return }
                    
                    self.doOpen()
                }
            }
        } else {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    withAnimation(animationSpring) {
                        self.isHovering = false
                    }
                    
                    if self.vm.notchState == .open && !self.vm.isHeaderPopoverActive && !SharingStateManager.shared.preventNotchClose {
                        self.vm.close()
                    }
                }
            }
        }
    }

    // MARK: - Gesture Handling

    private func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20

        if translation > Defaults[.gestureSensitivity] {
            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
            doOpen()
        }
    }

    private func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard !isHoveringProcessList else {
            if gestureProgress != .zero {
                withAnimation(animationSpring) {
                    gestureProgress = .zero
                }
            }
            return
        }
        guard vm.notchState == .open && !vm.isHoveringCalendar && !vm.isHoveringTodos else { return }

        gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            if !SharingStateManager.shared.preventNotchClose { 
                gestureProgress = .zero
                vm.close()
            }

            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
        }
    }

    private func handleNextTrackGesture(translation: CGFloat, phase: NSEvent.Phase) {
        handleHorizontalMediaGesture(translation: translation, phase: phase, feedback: -1) {
            musicManager.nextTrack()
        }
    }

    private func handlePreviousTrackGesture(translation: CGFloat, phase: NSEvent.Phase) {
        handleHorizontalMediaGesture(translation: translation, phase: phase, feedback: 1) {
            musicManager.previousTrack()
        }
    }

    private func handleHorizontalMediaGesture(
        translation: CGFloat,
        phase: NSEvent.Phase,
        feedback: CGFloat,
        action: () -> Void
    ) {
        guard isHorizontalMediaGestureContext else {
            resetHorizontalMediaGesture()
            return
        }
        guard phase != .ended else {
            resetHorizontalMediaGesture()
            return
        }
        guard !horizontalMediaGestureTriggered else { return }
        guard translation > Defaults[.gestureSensitivity] else { return }

        horizontalMediaGestureTriggered = true
        triggerHorizontalMediaFeedback(feedback)
        action()

        if Defaults[.enableHaptics] {
            haptics.toggle()
        }
    }

    private func resetHorizontalMediaGesture() {
        horizontalMediaGestureTriggered = false
    }

    private func triggerHorizontalMediaFeedback(_ feedback: CGFloat) {
        withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.62)) {
            horizontalMediaGestureFeedback = feedback
            if vm.notchState == .closed {
                gestureProgress = 2
            }
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            withAnimation(animationSpring) {
                horizontalMediaGestureFeedback = .zero
                if vm.notchState == .closed {
                    gestureProgress = .zero
                }
            }
        }
    }

    private var isHorizontalMediaGestureContext: Bool {
        switch vm.notchState {
        case .closed:
            return closedActivity == .music || closedActivity == .track

        case .open:
            return coordinator.currentView == .home && !musicManager.isPlayerIdle && isHoveringMusicArea
        }
    }
}

struct FullScreenDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let onDrop: () -> Void

    func dropEntered(info _: DropInfo) {
        isTargeted = true
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
    }

    func performDrop(info _: DropInfo) -> Bool {
        isTargeted = false
        onDrop()
        return true
    }

}

struct GeneralDropTargetDelegate: DropDelegate {
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        return false
    }
}

#Preview {
    let vm = BoringViewModel()
    vm.open()
    return ContentView()
        .environmentObject(vm)
        .frame(width: windowSize.width, height: windowSize.height)
}

private struct ChargingTrail: Shape {
    let notch: NotchShape
    let stationary: Bool
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let edge = notch.exposedEdge(in: rect)
        if stationary { return edge }
        return edge.trimmedPath(from: max(0, progress - 0.35), to: min(progress, 1))
    }
}

private struct ChargingEdge: View {
    let shape: NotchShape
    @ObservedObject private var battery = BatteryStatusViewModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Default(.chargingPulse) private var enabled
    @State private var progress: CGFloat = 0
    @State private var visible = false

    var body: some View {
        ChargingTrail(notch: shape, stationary: reduceMotion, progress: progress)
            .stroke(.green, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .shadow(color: .green, radius: 4)
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(true)
            .onChange(of: battery.isCharging) { _, charging in
                visible = enabled && charging
            }
            .task(id: visible) {
                progress = 0
                guard visible else { return }
                do {
                    try await Task.sleep(for: .milliseconds(100))
                    if !reduceMotion {
                        withAnimation(.easeInOut(duration: 1)) { progress = 1.35 }
                    }
                    try await Task.sleep(for: .seconds(1))
                    visible = false
                } catch { return }
            }
    }
}
