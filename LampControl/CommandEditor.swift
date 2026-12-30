import SwiftUI

/// Puts together what a Siri command is called, what it changes and what Siri answers.
struct CommandEditor: View {
    let home: LampHome
    @State var command: LampCommand
    let isNew: Bool
    @State private var synonyms: String
    @State private var isRunning = false
    @State private var isConfirmingDeletion = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    init(home: LampHome, command: LampCommand, isNew: Bool) {
        self.home = home
        self.isNew = isNew
        _command = State(initialValue: command)
        _synonyms = State(initialValue: command.synonyms.joined(separator: ", "))
    }

    /// The command as it would be saved.
    private var result: LampCommand {
        var command = command
        command.name = command.name.trimmingCharacters(in: .whitespacesAndNewlines)
        command.reply = command.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        command.synonyms = synonyms.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return command
    }

    private var takenName: String? { home.takenCommandName(of: result) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Movie Night", text: $command.name).accessibilityLabel("Name")
                    TextField("Other names, separated by commas", text: $synonyms)
                } header: {
                    Text("What You Say")
                } footer: {
                    if let takenName {
                        Text("Another command is already called “\(takenName)”.").foregroundStyle(.red)
                    } else {
                        Text("“Hey Siri, \(result.name.isEmpty ? "Movie Night" : result.name) with \(Bundle.main.appName)”")
                    }
                }
                ForEach(home.savedRooms) { room in
                    Section(room.name) { StepEditor(step: step(for: room), roomID: room.id, presets: home.presets) }
                }
                Section {
                    TextField("Standard answer", text: $command.reply, axis: .vertical)
                } header: {
                    Text("What Siri Answers")
                }
                Section {
                    Button(action: tryOut) {
                        HStack {
                            Text("Try It Now")
                            Spacer()
                            if isRunning { ProgressView() }
                        }
                    }
                    .disabled(command.steps.isEmpty || isRunning)
                    if !isNew {
                        Button("Delete Command", role: .destructive) { isConfirmingDeletion = true }
                            .confirmationDialog("Delete this command?", isPresented: $isConfirmingDeletion) {
                                Button("Delete Command", role: .destructive) {
                                    home.delete(command)
                                    dismiss()
                                }
                            }
                    }
                }
            }
            .navigationTitle(isNew ? "New Command" : "Edit Command")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        home.update(result)
                        dismiss()
                    }
                    .disabled(result.name.isEmpty || command.steps.isEmpty || takenName != nil)
                }
            }
            .failureAlert($failure)
        }
    }

    /// Nil leaves the room as it is.
    private func step(for room: SavedRoom) -> Binding<RoomStep?> {
        Binding {
            command.steps.first { $0.roomID == room.id }
        } set: { step in
            if let index = command.steps.firstIndex(where: { $0.roomID == room.id }) {
                if let step { command.steps[index] = step } else { command.steps.remove(at: index) }
            } else if let step {
                command.steps.append(step)
            }
        }
    }

    private func tryOut() {
        isRunning = true
        Task {
            do {
                let missing = try await home.perform(command.steps)
                if !missing.isEmpty { failure = "No answer from \(missing.formatted(.list(type: .and)))." }
            } catch {
                failure = error.localizedDescription
            }
            isRunning = false
        }
    }
}

private struct StepEditor: View {
    @Binding var step: RoomStep?
    let roomID: SavedRoom.ID
    let presets: [Preset]

    var body: some View {
        Picker("Power", selection: power) {
            Text("Leave As It Is").tag(Bool?.none)
            Text("Turn On").tag(Bool?.some(true))
            Text("Turn Off").tag(Bool?.some(false))
        }
        if step?.isOn == true {
            Picker("Colors", selection: Binding(get: { step?.presetID }, set: { step?.presetID = $0 })) {
                Text("Keep").tag(String?.none)
                ForEach(presets) { Text($0.name).tag(String?.some($0.id)) }
            }
            Toggle("Change Brightness", isOn: Binding(
                get: { step?.brightness != nil }, set: { step?.brightness = $0 ? 500 : nil }))
            if let brightness = step?.brightness {
                HStack {
                    Slider(value: Binding(
                        get: { Double(brightness) }, set: { step?.brightness = Int($0.rounded()) }
                    ), in: 10...1000, step: 10) { Text("Brightness") }
                        .accessibilityValue(brightness.asPercent)
                    Text(brightness.asPercent).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private var power: Binding<Bool?> {
        Binding(get: { step?.isOn }, set: { isOn in step = isOn.map { RoomStep(roomID: roomID, isOn: $0) } })
    }
}
