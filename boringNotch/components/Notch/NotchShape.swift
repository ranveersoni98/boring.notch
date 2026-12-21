//
//  NotchShape.swift
//  boringNotch
//
// Created by Kai Azim on 2023-08-24.
// Original source: https://github.com/MrKai77/DynamicNotchKit
// Modified by Alexander on 2025-05-18.

import SwiftUI

struct NotchShape: Shape {
    private var topCornerRadius: CGFloat
    private var bottomCornerRadius: CGFloat

    init(
        topCornerRadius: CGFloat? = nil,
        bottomCornerRadius: CGFloat? = nil
    ) {
        self.topCornerRadius = topCornerRadius ?? 6
        self.bottomCornerRadius = bottomCornerRadius ?? 14
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get {
            .init(
                topCornerRadius,
                bottomCornerRadius
            )
        }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = exposedEdge(in: rect)
        path.closeSubpath()
        return path
    }

    func exposedEdge(in rect: CGRect) -> Path {
        let top = min(topCornerRadius, rect.height / 2)
        let bottom = min(bottomCornerRadius, rect.height - top)

        func point(_ x: CGFloat, _ y: CGFloat, right: Bool = false) -> CGPoint {
            CGPoint(x: right ? rect.maxX - x : rect.minX + x, y: rect.minY + y)
        }

        var path = Path()
        path.move(to: point(0, 0))
        path.addQuadCurve(to: point(top, top), control: point(top, 0))
        path.addLine(to: point(top, rect.height - bottom))
        path.addQuadCurve(to: point(top + bottom, rect.height), control: point(top, rect.height))
        path.addLine(to: point(top + bottom, rect.height, right: true))
        path.addQuadCurve(
            to: point(top, rect.height - bottom, right: true),
            control: point(top, rect.height, right: true)
        )
        path.addLine(to: point(top, top, right: true))
        path.addQuadCurve(to: point(0, 0, right: true), control: point(top, 0, right: true))
        return path
    }
}

#Preview {
    NotchShape(topCornerRadius: 6, bottomCornerRadius: 14)
        .frame(width: 200, height: 32)
        .padding(10)
}
