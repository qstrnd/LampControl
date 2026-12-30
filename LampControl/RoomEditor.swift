import SwiftUI

/// Names a room and chooses its lamps.
struct RoomEditor: View {
    let home: LampHome
    @State var room: SavedRoom
    let isNew: Bool
    @State private var lamps: Set<SavedLamp.ID>
    @State private var isConfirmingDeletion = false
    @Environment(\.dismiss) private var dismiss

    init(home: LampHome, room: SavedRoom, isNew: Bool) {
        self.home = home
        self.isNew = isNew
        _room = State(initialValue: room)
        _lamps = State(initialValue: Set(home.entries.filter { $0.lamp.room == room.id }.map(\.id)))
    }

    private var name: String { room.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isTaken: Bool { home.isRoomNameTaken(name, by: room.id) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $room.name)
                } footer: {
                    if isTaken { Text("There is already a room with this name.").foregroundStyle(.red) }
                }
                Section {
                    ForEach(home.entries.sorted { $0.lamp.name.localizedStandardCompare($1.lamp.name) == .orderedAscending }) { entry in
                        let isChosen = lamps.contains(entry.id)
                        Button {
                            if isChosen { lamps.remove(entry.id) } else { lamps.insert(entry.id) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.lamp.name).foregroundStyle(.primary)
                                    if let other = otherRoom(of: entry) {
                                        Text(isChosen ? "Moves here from \(other)" : "In \(other)")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isChosen ? AnyShapeStyle(.blue) : AnyShapeStyle(.tertiary))
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                } header: {
                    Text("Lamps")
                } footer: {
                    Text("A lamp can be in one room only.")
                }
                if !isNew {
                    Button("Delete Room", role: .destructive) { isConfirmingDeletion = true }
                        .confirmationDialog("Delete this room?", isPresented: $isConfirmingDeletion) {
                            Button("Delete Room", role: .destructive) {
                                home.delete(room)
                                dismiss()
                            }
                        } message: {
                            Text("Its lamps are kept and shown under “Other”. Siri commands no longer change them.")
                        }
                }
            }
            .navigationTitle(isNew ? "New Room" : "Edit Room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        home.update(SavedRoom(id: room.id, name: name), lamps: lamps)
                        dismiss()
                    }
                    .disabled(name.isEmpty || isTaken)
                }
            }
        }
    }

    private func otherRoom(of entry: LampHome.Entry) -> String? {
        entry.lamp.room == room.id ? nil : home.savedRooms.first { $0.id == entry.lamp.room }?.name
    }
}
