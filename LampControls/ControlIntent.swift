import AppIntents
import WidgetKit

/// What the Control Center button does: the same as the button on the home screen, without any message.
///
/// Belongs to the app and to the extension that shows the button. As a `LiveActivityIntent` it always runs
/// in the app, so only the app needs the lamps' keys and access to the local network.
struct ToggleAllRoomsIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Turn All Rooms On or Off"
    /// The Shortcuts app already offers `ToggleLightsIntent`.
    static let isDiscoverable = false

    /// What the button expects to happen. Not used: the lamps may have been switched by another app since
    /// the button was drawn, and a tap should always do something.
    @Parameter(title: "On")
    var value: Bool

    @MainActor func perform() async throws -> some IntentResult {
        #if !LAMP_EXTENSION
        _ = try await LampHome.shared.performToggle()
        #endif
        return .result()
    }
}

/// Whether any lamp is on, as the app last saw it. The app writes it and the button shows it.
enum AllRoomsState {
    static let controlKind = "com.qstrnd.LampControl.all-rooms"
    private static let key = "isOn"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: "group.com.qstrnd.LampControl") }

    static var isOn: Bool { defaults?.bool(forKey: key) ?? false }

    static func show(isOn: Bool) {
        guard isOn != self.isOn else { return }
        defaults?.set(isOn, forKey: key)
        ControlCenter.shared.reloadControls(ofKind: controlKind)
    }
}
