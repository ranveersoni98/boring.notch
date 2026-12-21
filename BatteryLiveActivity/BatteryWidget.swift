import ActivityKit
import SwiftUI
import WidgetKit

@main
struct BatteryWidgets: WidgetBundle {
    var body: some Widget {
        if #available(macOS 27.3, *) { BatteryWidget() }
    }
}

@available(macOS 27.3, *)
struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BatteryAttributes.self) { context in
            HStack {
                Label("Mac Battery", systemImage: context.state.symbol)
                Spacer()
                Text("\(context.state.percent)%").monospacedDigit()
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Battery", systemImage: context.state.symbol)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.percent)%").monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: Double(context.state.percent), total: 100)
                        .tint(context.state.charging ? .green : .primary)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol)
            } compactTrailing: {
                Text("\(context.state.percent)%").monospacedDigit()
            } minimal: {
                Image(systemName: context.state.symbol)
            }
        }
    }
}
