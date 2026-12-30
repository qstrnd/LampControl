import AppIntents

/// A room that Siri and the Shortcuts app know by its name.
struct RoomEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Room"
    static let defaultQuery = RoomQuery()

    let id: SavedRoom.ID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "lamp.floor.fill"))
    }

    @MainActor static var all: [RoomEntity] {
        LampHome.shared.rooms.filter { !$0.id.isEmpty }.map { RoomEntity(id: $0.id, name: $0.name) }
    }
}

struct PresetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Preset"
    static let defaultQuery = PresetQuery()

    let id: Preset.ID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "paintpalette.fill"))
    }

    @MainActor static var all: [PresetEntity] {
        LampHome.shared.presets.map { PresetEntity(id: $0.id, name: $0.name) }
    }
}

/// A room together with a preset. Siri's phrases can contain only one name, so that
/// "Set Living Room to Candle" is possible only if both are one.
struct RoomPresetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Room and Preset"
    static let defaultQuery = RoomPresetQuery()

    let room: RoomEntity
    let preset: PresetEntity

    var id: String { "\(room.id)\n\(preset.id)" }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(room.name) to \(preset.name)", image: .init(systemName: "paintpalette.fill"),
            synonyms: ["the \(room.name) to \(preset.name)"])
    }

    @MainActor static var all: [RoomPresetEntity] {
        RoomEntity.all.flatMap { room in PresetEntity.all.map { RoomPresetEntity(room: room, preset: $0) } }
    }
}

struct CommandEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Command"
    static let defaultQuery = CommandQuery()

    let id: LampCommand.ID
    let name: String
    let synonyms: [String]

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)", image: .init(systemName: "wand.and.stars"), synonyms: synonyms.map { "\($0)" })
    }

    @MainActor static var all: [CommandEntity] {
        LampHome.shared.commands.map { CommandEntity(id: $0.id, name: $0.name, synonyms: $0.synonyms) }
    }
}

// MARK: - Queries

struct RoomQuery: EntityStringQuery {
    @MainActor func entities(for ids: [String]) -> [RoomEntity] { RoomEntity.all.filter { ids.contains($0.id) } }
    @MainActor func entities(matching text: String) -> [RoomEntity] { RoomEntity.all.filter { $0.name.isMentioned(by: text) } }
    @MainActor func suggestedEntities() -> [RoomEntity] { RoomEntity.all }
}

struct PresetQuery: EntityStringQuery {
    @MainActor func entities(for ids: [String]) -> [PresetEntity] { PresetEntity.all.filter { ids.contains($0.id) } }
    @MainActor func entities(matching text: String) -> [PresetEntity] { PresetEntity.all.filter { $0.name.isMentioned(by: text) } }
    @MainActor func suggestedEntities() -> [PresetEntity] { PresetEntity.all }
}

struct RoomPresetQuery: EntityStringQuery {
    @MainActor func entities(for ids: [String]) -> [RoomPresetEntity] { RoomPresetEntity.all.filter { ids.contains($0.id) } }
    @MainActor func entities(matching text: String) -> [RoomPresetEntity] {
        let all = RoomPresetEntity.all
        let exact = all.filter { $0.room.name.isMentioned(by: text) && $0.preset.name.isMentioned(by: text) }
        return exact.isEmpty ? all.filter { $0.room.name.isMentioned(by: text) || $0.preset.name.isMentioned(by: text) } : exact
    }
    @MainActor func suggestedEntities() -> [RoomPresetEntity] { RoomPresetEntity.all }
}

struct CommandQuery: EntityStringQuery {
    @MainActor func entities(for ids: [String]) -> [CommandEntity] { CommandEntity.all.filter { ids.contains($0.id) } }
    @MainActor func entities(matching text: String) -> [CommandEntity] {
        CommandEntity.all.filter { ([$0.name] + $0.synonyms).contains { $0.isMentioned(by: text) } }
    }
    @MainActor func suggestedEntities() -> [CommandEntity] { CommandEntity.all }
}

private extension String {
    /// Also true while only a part of the name has been typed.
    func isMentioned(by text: String) -> Bool {
        text.localizedStandardContains(self) || localizedStandardContains(text)
    }
}
