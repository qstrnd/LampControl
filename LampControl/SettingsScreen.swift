import AppIntents
import SwiftUI

/// Rooms, presets and Siri commands.
struct SettingsScreen: View {
    @Bindable var home: LampHome
    @State private var editing: Editing?
    @Environment(\.dismiss) private var dismiss

    private enum Editing: Identifiable {
        case room(SavedRoom, isNew: Bool)
        case command(LampCommand, isNew: Bool)

        var id: String {
            switch self {
            case .room(let room, _): room.id
            case .command(let command, _): command.id
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(home.savedRooms) { room in
                        row(room.name, detail: lamps(in: room)) { editing = .room(room, isNew: false) }
                    }
                    .onMove(perform: home.moveRooms)
                    Button("New Room", systemImage: "plus") { editing = .room(SavedRoom(name: ""), isNew: true) }
                } header: {
                    Text("Rooms")
                } footer: {
                    Text("Touch and hold a room to move it. Rooms without lamps are not shown on the home screen.")
                }
                Section {
                    Toggle("Most Used First", isOn: $home.sortsPresets)
                } header: {
                    Text("Presets")
                } footer: {
                    Text("Every room starts with the presets you leave on most often. Recent days count more. The order changes only after you leave the app.")
                }
                Section {
                    ForEach(home.commands) { command in
                        row(command.name, detail: summary(of: command)) { editing = .command(command, isNew: false) }
                    }
                    .onMove(perform: home.moveCommands)
                    Button("New Command", systemImage: "plus") { editing = .command(LampCommand(), isNew: true) }
                } header: {
                    Text("Siri Commands")
                } footer: {
                    Text("A command changes any number of rooms at once. Say its name and the app's: “Movie Night with \(Bundle.main.appName)”.")
                }
                if let room = home.rooms.first(where: { !$0.id.isEmpty }) {
                    Section {
                        ForEach(examples(for: room.name), id: \.self) { Text("“\($0) with \(Bundle.main.appName)”") }
                    } header: {
                        Text("Also Works")
                    } footer: {
                        Text("With every room and preset.")
                    }
                }
                Section {
                    ShortcutsLink().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                } footer: {
                    Text("To leave out the app's name, make a shortcut with a command or an Adjust Room action. Siri runs it when you say the shortcut's name.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editing) { editing in
                switch editing {
                case .room(let room, let isNew): RoomEditor(home: home, room: room, isNew: isNew)
                case .command(let command, let isNew): CommandEditor(home: home, command: command, isNew: isNew)
                }
            }
        }
    }

    private func row(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func lamps(in room: SavedRoom) -> String {
        let names = home.rooms.first { $0.id == room.id }?.entries.map(\.lamp.name) ?? []
        return names.isEmpty ? "No lamps" : names.formatted(.list(type: .and, width: .narrow))
    }

    private func summary(of command: LampCommand) -> String {
        let steps = command.steps.compactMap { step -> String? in
            guard let room = home.savedRooms.first(where: { $0.id == step.roomID }) else { return nil }
            guard step.isOn else { return "\(room.name) off" }
            let details = [home.presets.first { $0.id == step.presetID }?.name, step.brightness?.asPercent].compactMap(\.self)
            return "\(room.name) " + (details.isEmpty ? "on" : details.joined(separator: " "))
        }
        return steps.isEmpty ? "Does nothing" : steps.joined(separator: ", ")
    }

    private func examples(for room: String) -> [String] {
        ["Turn on \(room)", "Only \(room)", "Dim \(room)", "Turn everything off", "Toggle the lights"]
            + home.presets.prefix(1).map { "Set \(room) to \($0.name)" }
    }
}

extension Bundle {
    /// The name Siri listens for.
    var appName: String { object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Lamp Control" }
}
