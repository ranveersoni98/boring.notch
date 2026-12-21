//
//  TabSelectionView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//

import Defaults
import SwiftUI

struct TabModel: Identifiable {
    var id: NotchViews { view }
    let label: String
    let icon: String
    let view: NotchViews
}

struct TabSelectionView: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @Default(.boringShelf) private var boringShelf
    @Default(.showTodosTab) private var showTodosTab
    @Default(.systemActivityEnabled) private var systemActivityEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace var animation

    private var tabs: [TabModel] {
        var result = [TabModel(label: "Home", icon: "house.fill", view: .home)]
        if boringShelf {
            result.append(
                TabModel(label: "Shelf", icon: "tray.fill", view: .shelf)
            )
        }
        if systemActivityEnabled {
            result.append(
                TabModel(label: "System", icon: "chart.bar.xaxis", view: .systemActivity)
            )
        }
        if showTodosTab {
            result.append(
                TabModel(label: "Todos", icon: "checklist", view: .todos)
            )
        }
        return result
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                TabButton(label: tab.label, icon: tab.icon, selected: coordinator.currentView == tab.view) {
                    withAnimation(reduceMotion ? nil : StandardAnimations.selection) {
                        coordinator.currentView = tab.view
                    }
                }
                .frame(height: 26)
                .foregroundStyle(
                    tab.view == coordinator.currentView ? .white : .gray
                )
                .background {
                    if tab.view == coordinator.currentView {
                        Group {
                            if #available(macOS 26, *) {
                                Color.clear.glassEffect(.regular, in: .capsule)
                            } else {
                                Capsule().fill(Color(nsColor: .secondarySystemFill))
                            }
                        }
                            .matchedGeometryEffect(
                                id: "capsule",
                                in: animation
                            )
                    }
                }
            }
        }
        .clipShape(Capsule())
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel())
}
