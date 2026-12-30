import SwiftUI
import WidgetKit

@main
struct LampControls: WidgetBundle {
    var body: some Widget { AllRoomsControl() }
}

/// The button for Control Center, the Lock Screen and the Action button.
struct AllRoomsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: AllRoomsState.controlKind, provider: Provider()) { isOn in
            ControlWidgetToggle("All Lamps", isOn: isOn, action: ToggleAllRoomsIntent()) { isOn in
                Label(isOn ? "On" : "Off", systemImage: isOn ? "lightbulb.max.fill" : "lightbulb")
            }
            .tint(.orange)
        }
        .displayName("All Lamps")
        .description("Turns everything off, or the lamps that were on last back on.")
    }

    private struct Provider: ControlValueProvider {
        let previewValue = true
        func currentValue() async -> Bool { AllRoomsState.isOn }
    }
}
