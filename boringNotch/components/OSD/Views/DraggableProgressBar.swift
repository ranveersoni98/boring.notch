//
//  DraggableProgressBarView.swift
//  boringNotch
//
//  Created by Alexander on 2026-02-07.
//

import SwiftUI
import Defaults

public struct DraggableProgressBar: View {
    @Binding public var value: CGFloat
    public var onChange: ((CGFloat) -> Void)? = nil
    public var accentColor: Color? = nil
    public var compact: Bool = false
    public var isAdjustable: Bool

    public var onInteraction: ((Bool) -> Void)?
    @GestureState private var isDragging = false

    public init(value: Binding<CGFloat>, onChange: ((CGFloat) -> Void)? = nil, accentColor: Color? = nil, compact: Bool = false, isAdjustable: Bool = true, onInteraction: ((Bool) -> Void)? = nil) {
        self._value = value
        self.onChange = onChange
        self.accentColor = accentColor
        self.compact = compact
        self.isAdjustable = isAdjustable
        self.onInteraction = onInteraction
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.tertiary)
                Capsule()
                    .fill(fillStyle())
                    .frame(width: geo.size.width * displayValue)
                    .shadow(color: shadowColor(), radius: 8, x: 3)
                    .opacity(displayValue.isZero ? 0 : 1)
            }
            .frame(height: isDragging && !compact ? 9 : 6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(dragGesture(in: geo), including: isAdjustable ? .all : .none)
        }
        .frame(height: 22)
        .onChange(of: isDragging) { _, dragging in onInteraction?(dragging) }
        .animation(.smooth(duration: 0.12), value: isDragging)
        .accessibilityRepresentation {
            if isAdjustable {
                Slider(value: Binding(get: { displayValue }, set: { newValue in
                    onInteraction?(true)
                    updateValueClamped(newValue)
                    onInteraction?(false)
                }), in: 0...1, step: 0.05) {
                    Text(NSLocalizedString("OSD.ValueLabel", comment: "Label for OSD value slider"))
                }
            } else {
                Text("\(Int((displayValue * 100).rounded()))%")
            }
        }
    }

    private var displayValue: CGFloat {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    private func fillStyle() -> AnyShapeStyle {
        if let c = accentColor {
            if Defaults[.enableGradient] {
                return AnyShapeStyle(LinearGradient(
                    colors: [c, c.ensureMinimumBrightness(factor: 0.2)],
                    startPoint: .trailing,
                    endPoint: .leading
                ))
            } else {
                return AnyShapeStyle(c)
            }
        }

        if Defaults[.enableGradient] {
            return AnyShapeStyle(LinearGradient(
                colors: Defaults[.systemEventIndicatorUseAccent] ?
                [Color.effectiveAccent, Color.effectiveAccent.ensureMinimumBrightness(factor: 0.2)] :
                [Color.white, Color.white.opacity(0.2)],
                startPoint: .trailing,
                endPoint: .leading
            ))
        }

        return AnyShapeStyle(Defaults[.systemEventIndicatorUseAccent] ? Color.effectiveAccent : Color.white)
    }

    private func shadowColor() -> Color {
        guard Defaults[.systemEventIndicatorShadow] else { return .clear }
        if let c = accentColor { return c.ensureMinimumBrightness(factor: 0.7) }
        return Defaults[.systemEventIndicatorUseAccent] ? Color.effectiveAccent.ensureMinimumBrightness(factor: 0.7) : Color.white
    }

    private func dragGesture(in geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, isDragging, _ in
                isDragging = true
            }
            .onChanged { gesture in
                updateValue(from: gesture.location.x, in: geo.size.width)
            }
    }

    private func updateValue(from x: CGFloat, in width: CGFloat) {
        guard width > 0 else { return }
        let newValue = x / width
        updateValueClamped(newValue)
    }

    private func updateValueClamped(_ newValue: CGFloat) {
        let clamped = max(0, min(newValue, 1))
        if clamped != value {
            value = clamped
            onChange?(value)
        }
    }
}
