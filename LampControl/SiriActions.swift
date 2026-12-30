import AppIntents

/// Runs one of the user's own commands.
struct RunCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Command"
    static let description = IntentDescription("Runs a command you made in the app.")
    static var parameterSummary: some ParameterSummary { Summary("Run \(\.$command)") }

    @Parameter(title: "Command", requestValueDialog: "Which command?")
    var command: CommandEntity

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let command = LampHome.shared.commands.first(where: { $0.id == command.id }) else { throw CommandError.nothingToDo }
        let missing = try await LampHome.shared.perform(command.steps)
        return .result(dialog: .answer(command.reply.isEmpty ? "\(command.name) is set." : command.reply, missing: missing))
    }
}

struct TurnOnRoomIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn On Room"
    static let description = IntentDescription("Turns on the lamps of a room in their last colors.")
    static var parameterSummary: some ParameterSummary { Summary("Turn on \(\.$room)") }

    @Parameter(title: "Room", requestValueDialog: "Which room?")
    var room: RoomEntity

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let missing = try await LampHome.shared.perform([RoomStep(roomID: room.id, isOn: true)])
        return .result(dialog: .answer("\(room.name) is on.", missing: missing))
    }
}

struct TurnOffRoomIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Off Room"
    static let description = IntentDescription("Turns off the lamps of a room.")
    static var parameterSummary: some ParameterSummary { Summary("Turn off \(\.$room)") }

    @Parameter(title: "Room", requestValueDialog: "Which room?")
    var room: RoomEntity

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let missing = try await LampHome.shared.perform([RoomStep(roomID: room.id, isOn: false)])
        return .result(dialog: .answer("\(room.name) is off.", missing: missing))
    }
}

struct OnlyRoomIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn On Only One Room"
    static let description = IntentDescription("Turns on a room and turns all others off.")
    static var parameterSummary: some ParameterSummary { Summary("Turn on only \(\.$room)") }

    @Parameter(title: "Room", requestValueDialog: "Which room?")
    var room: RoomEntity

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let steps = LampHome.shared.rooms.map { RoomStep(roomID: $0.id, isOn: $0.id == room.id) }
        let missing = try await LampHome.shared.perform(steps)
        return .result(dialog: .answer("Only \(room.name) is on.", missing: missing))
    }
}

struct TurnEverythingOffIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Everything Off"
    static let description = IntentDescription("Turns off the lamps in all rooms.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let missing = try await LampHome.shared.perform(LampHome.shared.rooms.map { RoomStep(roomID: $0.id, isOn: false) })
        return .result(dialog: .answer("Everything is off.", missing: missing))
    }
}

struct ToggleLightsIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle the Lights"
    static let description = IntentDescription("Turns everything off. If nothing is on, turns the lamps back on that were on last.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let (rooms, missing) = try await LampHome.shared.performToggle()
        let answer = switch rooms.count {
        case 0: "Everything is off."
        case 1: "\(rooms[0]) is on."
        default: "\(rooms.formatted(.list(type: .and))) are on."
        }
        return .result(dialog: .answer(answer, missing: missing))
    }
}

struct ShowPresetIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Preset"
    static let description = IntentDescription("Shows a preset in a room and keeps the brightness.")
    static var parameterSummary: some ParameterSummary { Summary("Set \(\.$choice)") }

    @Parameter(title: "Room and Preset", requestValueDialog: "Which room and preset?")
    var choice: RoomPresetEntity

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let step = RoomStep(roomID: choice.room.id, isOn: true, presetID: choice.preset.id)
        let missing = try await LampHome.shared.perform([step])
        return .result(dialog: .answer("\(choice.room.name) shows \(choice.preset.name).", missing: missing))
    }
}

struct SetBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Room Brightness"
    static let description = IntentDescription("Sets all lamps of a room to the same brightness.")
    static var parameterSummary: some ParameterSummary { Summary("Set \(\.$room) to \(\.$percent) percent") }

    @Parameter(title: "Room", requestValueDialog: "Which room?")
    var room: RoomEntity

    @Parameter(title: "Percent", inclusiveRange: (1, 100), requestValueDialog: "How many percent?")
    var percent: Int

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let missing = try await LampHome.shared.perform([RoomStep(roomID: room.id, isOn: true, brightness: percent * 10)])
        return .result(dialog: .answer("\(room.name) is at \(percent) percent.", missing: missing))
    }
}

/// For the user's own shortcuts, where everything can be combined.
struct AdjustRoomIntent: AppIntent {
    static let title: LocalizedStringResource = "Adjust Room"
    static let description = IntentDescription("Turns on a room and sets its colors, its brightness, or both.")
    static var parameterSummary: some ParameterSummary {
        Summary("Turn on \(\.$room)") {
            \.$preset
            \.$percent
        }
    }

    @Parameter(title: "Room")
    var room: RoomEntity

    @Parameter(title: "Preset", description: "Leave empty to keep the colors.")
    var preset: PresetEntity?

    @Parameter(title: "Brightness in Percent", description: "Leave empty to keep the brightness.", inclusiveRange: (1, 100))
    var percent: Int?

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let step = RoomStep(roomID: room.id, isOn: true, presetID: preset?.id, brightness: percent.map { $0 * 10 })
        let missing = try await LampHome.shared.perform([step])
        return .result(dialog: .answer("\(room.name) is set.", missing: missing))
    }
}

extension IntentDialog {
    static func answer(_ text: String, missing: [String]) -> IntentDialog {
        guard !missing.isEmpty else { return "\(text)" }
        return "\(text) No answer from \(missing.formatted(.list(type: .and)))."
    }
}

/// What works with Siri without any setup. Every phrase must contain the app's name;
/// phrases without it are possible with the user's own shortcuts.
struct LampShortcuts: AppShortcutsProvider {
    static let shortcutTileColor: ShortcutTileColor = .orange

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RunCommandIntent(), phrases: [
            "\(\.$command) with \(.applicationName)",
            "\(\.$command) in \(.applicationName)",
            "Run \(\.$command) with \(.applicationName)",
            "Run \(\.$command) in \(.applicationName)",
            "Start \(\.$command) with \(.applicationName)",
            "Run a \(.applicationName) command",
        ], shortTitle: "My Commands", systemImageName: "wand.and.stars")
        AppShortcut(intent: TurnOnRoomIntent(), phrases: [
            "Turn on \(\.$room) with \(.applicationName)",
            "Turn on \(\.$room) in \(.applicationName)",
            "Turn on the \(\.$room) with \(.applicationName)",
            "Turn on the \(\.$room) in \(.applicationName)",
            "Turn on a room with \(.applicationName)",
        ], shortTitle: "Turn On", systemImageName: "lightbulb.fill")
        AppShortcut(intent: TurnOffRoomIntent(), phrases: [
            "Turn off \(\.$room) with \(.applicationName)",
            "Turn off \(\.$room) in \(.applicationName)",
            "Turn off the \(\.$room) with \(.applicationName)",
            "Turn off the \(\.$room) in \(.applicationName)",
            "Turn off a room with \(.applicationName)",
        ], shortTitle: "Turn Off", systemImageName: "lightbulb.slash")
        AppShortcut(intent: OnlyRoomIntent(), phrases: [
            "Only \(\.$room) with \(.applicationName)",
            "Only \(\.$room) in \(.applicationName)",
            "Turn on only \(\.$room) with \(.applicationName)",
            "Turn on only the \(\.$room) with \(.applicationName)",
        ], shortTitle: "Only One Room", systemImageName: "scope")
        AppShortcut(intent: TurnEverythingOffIntent(), phrases: [
            "Turn everything off with \(.applicationName)",
            "Turn off everything with \(.applicationName)",
            "Turn everything off in \(.applicationName)",
            "Everything off with \(.applicationName)",
        ], shortTitle: "Everything Off", systemImageName: "power")
        AppShortcut(intent: ToggleLightsIntent(), phrases: [
            "Toggle the lights with \(.applicationName)",
            "Toggle the lights in \(.applicationName)",
            "Toggle \(.applicationName)",
            "Switch the lights with \(.applicationName)",
        ], shortTitle: "Toggle", systemImageName: "lightswitch.on")
        AppShortcut(intent: ShowPresetIntent(), phrases: [
            "Set \(\.$choice) with \(.applicationName)",
            "Set \(\.$choice) in \(.applicationName)",
            "Change \(\.$choice) with \(.applicationName)",
            "Show a preset with \(.applicationName)",
        ], shortTitle: "Show Preset", systemImageName: "paintpalette.fill")
        AppShortcut(intent: SetBrightnessIntent(), phrases: [
            "Set the brightness of \(\.$room) with \(.applicationName)",
            "Set \(\.$room) brightness with \(.applicationName)",
            "Dim \(\.$room) with \(.applicationName)",
            "Dim the \(\.$room) with \(.applicationName)",
            "Set the brightness with \(.applicationName)",
        ], shortTitle: "Brightness", systemImageName: "sun.max.fill")
    }
}
