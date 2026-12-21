//
//  drop.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on  04/08/24.
//

import Defaults
import Foundation
import SwiftUI

// MARK: - Standardized Animations
/// Centralized animation definitions for consistent UI behavior across the app.
enum StandardAnimations {
    /// Interactive spring for responsive UI (used for notch interactions)
    static let interactive = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)
    
    private static func notchSpring(_ duration: Double, bounce: Double = 0) -> Animation? {
        guard Defaults[.enableOpeningAnimation] else { return nil }
        let speed = max(0.1, Defaults[.animationSpeedMultiplier])
        return .spring(duration: duration / speed, bounce: bounce)
    }

    static var open: Animation? { notchSpring(0.36, bounce: 0.08) }
    static var close: Animation? { notchSpring(0.26) }
    static var activity: Animation? { notchSpring(0.28, bounce: 0.04) }
    static var selection: Animation? { notchSpring(0.23) }

    /// Bouncy spring for playful animations
    @available(macOS 14.0, *)
    static var bouncy: Animation {
        Animation.spring(.bouncy(duration: 0.4))
    }
    
    /// Smooth animation for general transitions
    static let smooth = Animation.smooth
    
    /// Timing curve fallback for older macOS versions
    static let timingCurve = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.7)
}

public class BoringAnimations {
    @Published var notchStyle: Style = .notch
        
    var animation: Animation {
        if #available(macOS 14.0, *), notchStyle == .notch {
            StandardAnimations.bouncy
        } else {
            StandardAnimations.timingCurve
        }
    }
}
