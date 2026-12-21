//
//  OpenNotchOSD.swift
//  boringNotch
//
//  Created by Alexander on 2024-11-23.
//

import SwiftUI
import Defaults

struct OpenNotchOSD: View {
    @EnvironmentObject private var vm: BoringViewModel
    @State private var activeInteraction: (type: SneakContentType, screenUUID: String?)?
    @Binding var type: SneakContentType
    @Binding var value: CGFloat
    @Binding var icon: String
    @Binding var accent: Color?
    var compact = true
    var isClosedActivity = false
    @ObservedObject private var volumeManager = VolumeManager.shared
    @Default(.osdBrightnessSource) private var brightnessSource
    @Default(.showOpenNotchOSDPercentage) private var showOpenPercentage
    @Default(.showClosedNotchOSDPercentage) private var showClosedPercentage

    private var title: LocalizedStringKey {
        switch type {
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .backlight: "Backlight"
        case .mic: "Mic"
        default: ""
        }
    }

    private var displayValue: CGFloat {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    private var isAdjustable: Bool {
        switch type {
        case .volume:
            volumeManager.canChangeVolume && !volumeManager.usesExternalVolumeControl
        case .brightness:
            switch brightnessSource {
            case .builtin: true
            case .betterDisplay: !BetterDisplayManager.shared.isBetterDisplayAvailable
            case .lunar: !LunarManager.shared.isLunarAvailable
            }
        default:
            false
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            OSDIconView(eventType: type, icon: icon, value: displayValue, accent: accent)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24)
                .accessibilityHidden(true)

            if type == .mic {
                Text(value > 0 ? "Unmuted" : "Muted")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            } else {
                if isClosedActivity && !compact {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                DraggableProgressBar(
                    value: $value,
                    onChange: updateSystemValue,
                    accentColor: accent,
                    compact: compact,
                    isAdjustable: isAdjustable,
                    onInteraction: setInteraction
                )
                .id(type)
                if type == .volume && displayValue.isZero {
                    Text("Muted")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if isClosedActivity ? showClosedPercentage : showOpenPercentage {
                    Text("\(Int((displayValue * 100).rounded()))%")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .contentTransition(.numericText())
                        .frame(width: 34, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 9)
        .frame(height: isClosedActivity ? (compact ? 30 : 38) : 28)
        .background {
            if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 11))
            } else {
                RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.09))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(title))
        .onChange(of: type) { endInteraction() }
        .onChange(of: vm.screenUUID) { endInteraction() }
        .onDisappear { endInteraction() }
    }

    private func setInteraction(_ isInteracting: Bool) {
        if isInteracting {
            guard activeInteraction == nil else { return }
            activeInteraction = (type, vm.screenUUID)
            BoringViewCoordinator.shared.setSystemControlInteraction(true, type: type, on: vm.screenUUID)
        } else {
            endInteraction()
        }
    }

    private func endInteraction() {
        guard let interaction = activeInteraction else { return }
        activeInteraction = nil
        BoringViewCoordinator.shared.setSystemControlInteraction(false, type: interaction.type, on: interaction.screenUUID)
    }

    private func updateSystemValue(_ newVal: CGFloat) {
        switch type {
        case .volume:
            volumeManager.setAbsolute(Float32(newVal))
        case .brightness:
            BrightnessManager.shared.setAbsolute(value: Float32(newVal))
        default:
            break
        }
    }
}

#Preview {
    OpenNotchOSD(type: .constant(.volume), value: .constant(0.5), icon: .constant(""), accent: .constant(nil))
        .environmentObject(BoringViewModel())
        .padding()
        .background(Color.gray)
}
