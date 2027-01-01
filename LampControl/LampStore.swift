import Foundation
import TuyaLAN

/// Where local keys are kept, by `SavedLamp.id`.
protocol KeyStoring: Sendable {
    func key(for id: String) throws -> String?
    func setKey(_ key: String, for id: String) throws
    func deleteKey(for id: String) throws
}

struct KeychainKeys: KeyStoring {
    var service = "com.qstrnd.LampControl"

    private func item(_ id: String) -> KeychainItem { KeychainItem(service: service, account: "lamp-\(id)") }

    func key(for id: String) throws -> String? { try item(id).read() }
    func setKey(_ key: String, for id: String) throws { try item(id).write(key) }
    func deleteKey(for id: String) throws { try item(id).delete() }
}

/// Keeps the lamps, rooms, presets and commands in the user defaults, and the lamps' keys only in the key store.
struct LampStore {
    /// Nil keeps the list only as long as the app runs.
    var defaults: UserDefaults? = .standard
    var keys: any KeyStoring = KeychainKeys()
    /// The single lamp that earlier versions stored.
    var legacyKey = KeychainItem(service: "com.qstrnd.LampControl", account: "local-key")

    private static let lampsKey = "lamps"
    private static let presetsKey = "presets"
    private static let eveningAddedKey = "eveningPresetAdded"
    private static let startersUpdatedKey = "startersUpdated"
    private static let gradientsAddedKey = "gradientPresetsAdded"
    private static let roomsKey = "rooms"
    private static let commandsKey = "commands"
    private static let lastOnKey = "lastOn"
    private static let statesKey = "lastStates"
    private static let presetHistoryKey = "presetHistory"
    private static let formerPresetUsesKey = "presetUses"
    private static let sortsPresetsKey = "sortsPresetsByUse"
    private static let keysRenewedKey = "keysReadableWhileLocked"

    func loadLamps() -> [SavedLamp] {
        if let data = defaults?.data(forKey: Self.lampsKey) {
            return (try? JSONDecoder().decode([SavedLamp].self, from: data)) ?? []
        }
        return migrateLegacyLamp().map { [$0] } ?? []
    }

    func saveLamps(_ lamps: [SavedLamp]) {
        defaults?.set(try? JSONEncoder().encode(lamps), forKey: Self.lampsKey)
    }

    func loadPresets() -> [Preset] {
        guard let data = defaults?.data(forKey: Self.presetsKey),
              let presets = try? JSONDecoder().decode([Preset].self, from: data) else { return Preset.starters }
        let needsGradients = defaults?.bool(forKey: Self.gradientsAddedKey) == false
        let updated = updateStarters(in: presets.filter { !$0.looks.isEmpty })
        guard needsGradients else { return updated }
        // Siri could not tell two presets with the same name apart.
        let new = Preset.gradients.map { gradient in
            var gradient = gradient
            if updated.contains(where: { $0.name.isSameName(as: gradient.name) }) { gradient.name += " Gradient" }
            return gradient
        }
        savePresets(updated + new)
        return updated + new
    }

    /// Brings the presets an earlier version started with up to date. Done only once, so that they can be deleted.
    private func updateStarters(in saved: [Preset]) -> [Preset] {
        guard let defaults, !defaults.bool(forKey: Self.startersUpdatedKey) else { return saved }
        var presets = saved
        if !defaults.bool(forKey: Self.eveningAddedKey) {
            // The first version had no "Evening", and called "Daylight" "White".
            let white = presets.firstIndex { $0.id == "white" }
            if let white, presets[white].name == "White" { presets[white].name = "Daylight" }
            presets.insert(.evening, at: white.map { $0 + 1 } ?? 0)
        }
        // Presets that were changed or that a command uses stay.
        let used = Set(loadCommands().flatMap(\.steps).compactMap(\.presetID))
        presets.removeAll { Preset.formerStarters.contains($0) && !used.contains($0.id) }
        let new = Preset.starters.filter { ["lavender", "citrus", "neon", "ember"].contains($0.id) }
        let starters = Set((Preset.starters + Preset.formerStarters).map(\.id))
        presets.insert(contentsOf: new, at: presets.lastIndex { starters.contains($0.id) }.map { $0 + 1 } ?? 0)
        savePresets(presets)
        return presets
    }

    func savePresets(_ presets: [Preset]) {
        defaults?.set(try? JSONEncoder().encode(presets), forKey: Self.presetsKey)
        defaults?.set(true, forKey: Self.startersUpdatedKey)
        defaults?.set(true, forKey: Self.gradientsAddedKey)
    }

    /// Starts with the numbers of taps if only an earlier version has run.
    func loadPresetHistory(now: Date) -> PresetHistory {
        if let history = load(PresetHistory.self, Self.presetHistoryKey) { return history }
        guard let uses = load([SavedRoom.ID: [Preset.ID: Int]].self, Self.formerPresetUsesKey) else { return PresetHistory() }
        let history = PresetHistory(uses: uses, now: now)
        savePresetHistory(history)
        defaults?.removeObject(forKey: Self.formerPresetUsesKey)
        return history
    }
    func savePresetHistory(_ history: PresetHistory) { save(history, Self.presetHistoryKey) }

    func loadSortsPresets() -> Bool { defaults?.object(forKey: Self.sortsPresetsKey) as? Bool ?? true }
    func saveSortsPresets(_ sorts: Bool) { defaults?.set(sorts, forKey: Self.sortsPresetsKey) }

    func loadRooms() -> [SavedRoom] { load([SavedRoom].self, Self.roomsKey) ?? [] }
    func saveRooms(_ rooms: [SavedRoom]) { save(rooms, Self.roomsKey) }

    func loadCommands() -> [LampCommand] { load([LampCommand].self, Self.commandsKey) ?? [] }
    func saveCommands(_ commands: [LampCommand]) { save(commands, Self.commandsKey) }

    /// The lamps that were on most recently.
    func loadLastOn() -> Set<SavedLamp.ID> { load(Set<SavedLamp.ID>.self, Self.lastOnKey) ?? [] }
    func saveLastOn(_ lamps: Set<SavedLamp.ID>) { save(lamps, Self.lastOnKey) }

    /// What the lamps showed last, so that the app can start with it.
    func loadStates() -> [SavedLamp.ID: LampState] { load([SavedLamp.ID: LampState].self, Self.statesKey) ?? [:] }
    func saveStates(_ states: [SavedLamp.ID: LampState]) { save(states, Self.statesKey) }

    private func load<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults?.set(try? JSONEncoder().encode(value), forKey: key)
    }

    /// Earlier versions saved keys that can't be read while the device is locked, as Siri needs.
    /// Writing them again changes that. Does nothing once all have been written.
    func renewKeys(for lamps: [SavedLamp]) {
        guard let defaults, !defaults.bool(forKey: Self.keysRenewedKey) else { return }
        do {
            for lamp in lamps {
                if let key = try keys.key(for: lamp.id) { try keys.setKey(key, for: lamp.id) }
            }
            defaults.set(true, forKey: Self.keysRenewedKey)
        } catch {}  // tried again next time
    }

    private func migrateLegacyLamp() -> SavedLamp? {
        guard let defaults, let host = defaults.string(forKey: "lampHost"),
              let key = try? legacyKey.read() else { return nil }
        let lamp = SavedLamp(deviceID: defaults.string(forKey: "lampDeviceID") ?? "", name: "Lamp", host: host)
        guard (try? keys.setKey(key, for: lamp.id)) != nil else { return nil }
        saveLamps([lamp])
        try? legacyKey.delete()
        defaults.removeObject(forKey: "lampHost")
        defaults.removeObject(forKey: "lampDeviceID")
        return lamp
    }
}
