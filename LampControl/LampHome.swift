import Foundation
import Observation
import SwiftUI
import TuyaLAN

/// Searches the network for lamps. `NetworkFinder` is the real one; tests use a fake.
protocol LampFinding: Sendable {
    /// Addresses that could be lamps.
    func candidates(excluding known: Set<String>) async throws -> [String]
    func accepts(_ key: LocalKey, host: String) async -> Bool
}

struct NetworkFinder: LampFinding {
    private let finder = LampFinder()

    func candidates(excluding known: Set<String>) async throws -> [String] {
        guard let network = LocalNetwork.current() else { return [] }
        return try await finder.openHosts(among: network.hosts.filter { !known.contains($0) })
    }

    func accepts(_ key: LocalKey, host: String) async -> Bool {
        await finder.accepts(key, host: host)
    }
}

/// All lamps the user has added: stores them, finds them on the network and keeps them up to date.
@MainActor
@Observable
final class LampHome {
    /// A saved lamp together with its live state.
    @MainActor
    @Observable
    final class Entry: Identifiable {
        fileprivate(set) var lamp: SavedLamp
        let model: LampModel
        nonisolated let id: String

        fileprivate init(lamp: SavedLamp, lastState: LampState? = nil) {
            self.lamp = lamp
            id = lamp.id
            model = LampModel(lastState: lastState)
        }
    }

    private(set) var entries: [Entry] = []
    /// Shared by all rooms.
    private(set) var presets: [Preset] = []
    /// Whether every room shows the presets used most in it lately first.
    var sortsPresets = true {
        didSet {
            store.saveSortsPresets(sortsPresets)
            sortPresets()
        }
    }
    /// In the user's order, including rooms without lamps.
    private(set) var savedRooms: [SavedRoom] = []
    private(set) var commands: [LampCommand] = []
    private(set) var isSearching = false
    /// Why the last search could not run, for example without local network access.
    private(set) var searchError: TuyaError?

    /// Told whether any lamp is on, whenever that is known.
    @ObservationIgnored var showState: (Bool) -> Void = { _ in }

    @ObservationIgnored private let store: LampStore
    @ObservationIgnored private let finder: any LampFinding
    @ObservationIgnored private let makeClient: (String, LocalKey) -> any LampControlling
    /// Lamps added while a search is running need another one.
    @ObservationIgnored private var needsSearch = false
    /// Whether the app is on screen. Otherwise connections are closed after every command.
    @ObservationIgnored private var isInUse = false
    @ObservationIgnored private var runningCommands = 0
    @ObservationIgnored private var runningRefreshes = 0
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var presetHistory: PresetHistory {
        didSet { if presetHistory != oldValue { store.savePresetHistory(presetHistory) } }
    }
    /// What the presets are sorted by. Follows `presetHistory` only when the app leaves the screen or
    /// returns to it, so that no preset moves away from under a finger.
    private var sortedHistory: PresetHistory
    /// The lamps that were on when any was last on. `toggleAll` turns these on again.
    private var lastOn: Set<SavedLamp.ID> = []

    init(
        store: LampStore = LampStore(),
        finder: any LampFinding = NetworkFinder(),
        makeClient: @escaping (String, LocalKey) -> any LampControlling = { LampClient(host: $0, localKey: $1) },
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.finder = finder
        self.now = now
        self.makeClient = makeClient
        presetHistory = store.loadPresetHistory(now: now())
        sortedHistory = PresetHistory()
        let states = store.loadStates()
        entries = store.loadLamps().map { Entry(lamp: $0, lastState: states[$0.id]) }
        presets = store.loadPresets()
        sortsPresets = store.loadSortsPresets()
        savedRooms = store.loadRooms()
        commands = store.loadCommands()
        lastOn = store.loadLastOn()
        sortPresets()
        addMissingRooms()
        entries.forEach(connect)
    }

    /// The rooms that have lamps, in the user's order; lamps without a room come last.
    var rooms: [LampRoom] {
        let lamps = Dictionary(grouping: entries, by: \.lamp.room)
        return (savedRooms + [SavedRoom(id: "", name: "Other")]).compactMap { room in
            lamps[room.id].map { entries in
                LampRoom(room, entries: entries.sorted {
                    $0.lamp.name.localizedStandardCompare($1.lamp.name) == .orderedAscending
                })
            }
        }
    }

    // MARK: - Rooms

    /// Adds or renames a room and puts exactly these lamps in it. Its other lamps are left without a room.
    func update(_ room: SavedRoom, lamps: Set<SavedLamp.ID>) {
        if let index = savedRooms.firstIndex(where: { $0.id == room.id }) {
            savedRooms[index] = room
        } else {
            savedRooms.append(room)
        }
        for entry in entries {
            if lamps.contains(entry.id) {
                entry.lamp.room = room.id
            } else if entry.lamp.room == room.id {
                entry.lamp.room = ""
            }
        }
        save()
    }

    /// Its lamps are kept, without a room.
    func delete(_ room: SavedRoom) {
        savedRooms.removeAll { $0.id == room.id }
        for entry in entries where entry.lamp.room == room.id { entry.lamp.room = "" }
        presetHistory.remove(room: room.id)
        for index in commands.indices { commands[index].steps.removeAll { $0.roomID == room.id } }
        store.saveCommands(commands)
        save()
    }

    func moveRooms(from offsets: IndexSet, to destination: Int) {
        savedRooms.move(fromOffsets: offsets, toOffset: destination)
        save()
    }

    /// Siri could not tell two rooms with the same name apart.
    func isRoomNameTaken(_ name: String, by other: SavedRoom.ID) -> Bool {
        savedRooms.contains { $0.id != other && $0.name.isSameName(as: name) }
    }

    /// Before rooms could be edited, lamps contained the name of their room. It became the room's ID.
    private func addMissingRooms() {
        let missing = Set(entries.map(\.lamp.room)).subtracting(savedRooms.map(\.id)).subtracting([""])
        savedRooms += missing.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { SavedRoom(id: $0, name: $0) }
    }

    /// The room an imported lamp belongs to. Makes a new one if needed.
    private func roomID(named name: String) -> SavedRoom.ID {
        if name.isEmpty { return "" }
        let room = savedRooms.first { $0.name.isSameName(as: name) } ?? savedRooms.first { $0.id == name }
        if let room { return room.id }
        savedRooms.append(SavedRoom(id: name, name: name))
        return name
    }

    // MARK: - Commands

    /// Adds a command or changes an existing one.
    func update(_ command: LampCommand) {
        if let index = commands.firstIndex(where: { $0.id == command.id }) {
            commands[index] = command
        } else {
            commands.append(command)
        }
        store.saveCommands(commands)
    }

    /// A name of this command that another one has already, as Siri could not tell them apart.
    func takenCommandName(of command: LampCommand) -> String? {
        let others = commands.filter { $0.id != command.id }.flatMap { [$0.name] + $0.synonyms }
        return ([command.name] + command.synonyms).first { name in others.contains { $0.isSameName(as: name) } }
    }

    func delete(_ command: LampCommand) {
        commands.removeAll { $0.id == command.id }
        store.saveCommands(commands)
    }

    func moveCommands(from offsets: IndexSet, to destination: Int) {
        commands.move(fromOffsets: offsets, toOffset: destination)
        store.saveCommands(commands)
    }

    /// Carries out the steps and waits until the lamps have confirmed them. Also works while the app
    /// is not on screen. Returns the names of lamps that didn't answer.
    @discardableResult
    func perform(_ steps: [RoomStep]) async throws -> [String] {
        let rooms = rooms
        let targets = steps.compactMap { step in rooms.first { $0.id == step.roomID }.map { (step: step, room: $0) } }
        return try await perform(in: targets.map(\.room)) {
            for (step, room) in targets {
                let preset = presets.first { $0.id == step.presetID }
                room.perform(step, preset: preset)
                if step.isOn { notePresets(chosen: preset) }
            }
            return targets.flatMap(\.room.entries)
        }
    }

    /// Like `toggleAll`, but also works while the app is not on screen. Returns the rooms that were
    /// turned on, none if everything was turned off, and the names of lamps that didn't answer.
    func performToggle() async throws -> (roomsOn: [String], missing: [String]) {
        var roomsOn: [String] = []
        let missing = try await perform(in: rooms) {
            guard !isOn else {
                turnAllOff()
                return entries
            }
            let lamps = lampsToTurnOn
            roomsOn = roomsToTurnOn
            lamps.forEach { $0.model.setPower(true) }
            return lamps
        }
        return (roomsOn, missing)
    }

    /// Connects to the rooms' lamps, then runs `change`, which returns the lamps it is about.
    private func perform(in rooms: [LampRoom], change: () -> [Entry]) async throws -> [String] {
        runningCommands += 1
        do {
            let missing = try await performConnected(in: rooms, change: change)
            await finishCommand()
            return missing
        } catch {
            await finishCommand()
            throw error
        }
    }

    private func finishCommand() async {
        runningCommands -= 1
        if !isInUse, runningCommands == 0 { await disconnect() }
    }

    private func performConnected(in rooms: [LampRoom], change: () -> [Entry]) async throws -> [String] {
        guard !rooms.isEmpty else { throw CommandError.nothingToDo }
        let lamps = rooms.flatMap(\.entries)

        connectUnconfigured()
        await refresh(lamps)
        // A single silent lamp has probably no power, but a silent room may have got new addresses.
        // Lamps that were never found don't count, or they would delay every command.
        let isRoomSilent = rooms.contains { room in
            room.reachable.isEmpty && room.entries.contains { $0.lamp.host != nil }
        }
        if isRoomSilent || lamps.allSatisfy({ !$0.model.isReachable }) {
            await search()
            while isSearching, !Task.isCancelled { try await Task.sleep(for: .milliseconds(100)) }
        }

        rememberLampsOn()
        let changed = change()
        rememberLampsOn()
        notePresets()
        for lamp in changed { await lamp.model.finishSending() }
        notePresets()  // a change may have failed
        if entries.contains(where: \.model.isReachable) { showState(isOn) }
        guard changed.contains(where: \.model.isReachable) else {
            throw searchError == .localNetworkDenied ? CommandError.noLocalNetwork : .noAnswer
        }
        return changed.filter { $0.lamp.host != nil && !$0.model.isReachable }.map(\.lamp.name)
    }

    /// Everything Siri has to know by name.
    var spokenNames: [String] {
        rooms.map(\.name) + presets.map(\.name) + commands.flatMap { [$0.name] + $0.synonyms }
    }

    // MARK: - Switching

    /// The lamps that are on. Those that can't be reached don't count.
    var lampsOn: Set<SavedLamp.ID> {
        Set(entries.filter { $0.model.isReachable && $0.model.state?.isOn == true }.map(\.id))
    }

    var isOn: Bool { !lampsOn.isEmpty }

    /// Whether `toggleAll` has any lamp to switch.
    var canToggleAll: Bool { isOn || lampsToTurnOn.contains(where: \.model.isReachable) }

    /// Turns everything off, or if nothing is on, the lamps that were on last. All others stay off.
    func toggleAll() {
        if isOn {
            rememberLampsOn()
            turnAllOff()
        } else {
            for lamp in lampsToTurnOn where lamp.model.isReachable { lamp.model.setPower(true) }
        }
    }

    /// The names of the rooms `toggleAll` turns on when nothing is on.
    var roomsToTurnOn: [String] {
        let lamps = Set(lampsToTurnOn.map(\.id))
        return rooms.filter { $0.entries.contains { lamps.contains($0.id) } }.map(\.name)
    }

    /// All lamps, if none is known to have been on.
    private var lampsToTurnOn: [Entry] {
        let last = entries.filter { lastOn.contains($0.id) }
        return last.isEmpty ? entries : last
    }

    /// To be called after lamps were switched or got other colors on the screen.
    func lampsChanged() {
        // While reading, lamps that were all turned off by another app seem to go off one after another.
        if runningRefreshes == 0 { rememberLampsOn() }
        notePresets()
    }

    private func rememberLampsOn() {
        let lamps = lampsOn
        // Away from home nothing is known about the lamps.
        if entries.contains(where: \.model.isReachable) { showState(!lamps.isEmpty) }
        guard !lamps.isEmpty, lamps != lastOn else { return }
        lastOn = lamps
        store.saveLastOn(lamps)
    }

    func turnAllOff() {
        rooms.forEach { $0.setPower(false) }
    }

    /// Turns this room on and all others off.
    func turnOnOnly(_ room: LampRoom) {
        rooms.forEach { $0.setPower($0.id == room.id) }
    }

    // MARK: - Presets

    /// In the order to show them in this room. Those with equal points, such as none, keep their usual order.
    func presets(for room: LampRoom) -> [Preset] {
        guard sortsPresets else { return presets }
        let now = now()
        let ranked = presets.enumerated().map {
            (offset: $0.offset, preset: $0.element, points: sortedHistory.points(of: $0.element.id, in: room.id, at: now))
        }
        return ranked.sorted { $0.points == $1.points ? $0.offset < $1.offset : $0.points > $1.points }.map(\.preset)
    }

    func apply(_ preset: Preset, in room: LampRoom) {
        room.apply(preset)
        notePresets(chosen: preset)
    }

    /// The preset that each room is lit with, if any.
    var shownPresets: [LampRoom.ID: Preset.ID] {
        Dictionary(uniqueKeysWithValues: rooms.compactMap { room in shownPreset(in: room).map { (room.id, $0) } })
    }

    /// Of presets with the same colors, the one that was chosen, or else the one known to be shown before.
    private func shownPreset(in room: LampRoom, chosen: Preset? = nil) -> Preset.ID? {
        if let chosen, room.isLit(with: chosen) { return chosen.id }
        let shown = presets.filter(room.isLit).map(\.id)
        let noted = presetHistory.stays[room.id]?.preset
        return shown.first { $0 == noted } ?? shown.first
    }

    /// Keeps track of what the rooms show, however it came on.
    private func notePresets(chosen: Preset? = nil) {
        // Until all lamps have been read, a room can seem to show something else. Called again after that.
        guard runningRefreshes == 0 else { return }
        var history = presetHistory
        let now = now()
        for room in rooms {
            let shown = shownPreset(in: room, chosen: chosen)
            // A lamp that stops answering doesn't end anything.
            if shown == nil, let noted = history.stays[room.id]?.preset,
               presets.contains(where: { $0.id == noted && room.wasLit(with: $0) }) { continue }
            history.show(shown, in: room.id, at: now)
        }
        presetHistory = history
    }

    private func sortPresets() {
        presetHistory.settle(at: now())
        sortedHistory = presetHistory
    }

    func addPreset(named name: String, from room: LampRoom) {
        guard !room.looks.isEmpty else { return }
        presets.append(Preset(name: name, looks: room.looks))
        store.savePresets(presets)
    }

    func rename(_ preset: Preset, to name: String) {
        change(preset) { $0.name = name }
    }

    /// Replaces the preset's colors with the ones the room shows.
    func update(_ preset: Preset, from room: LampRoom) {
        guard !room.looks.isEmpty else { return }
        change(preset) { $0.looks = room.looks }
    }

    func delete(_ preset: Preset) {
        presets.removeAll { $0.id == preset.id }
        store.savePresets(presets)
        presetHistory.remove(preset: preset.id)
        for command in commands.indices {
            for step in commands[command].steps.indices where commands[command].steps[step].presetID == preset.id {
                commands[command].steps[step].presetID = nil
            }
        }
        store.saveCommands(commands)
    }

    private func change(_ preset: Preset, _ update: (inout Preset) -> Void) {
        guard let index = presets.firstIndex(where: { $0.id == preset.id }) else { return }
        update(&presets[index])
        store.savePresets(presets)
    }

    // MARK: - Running

    /// Keeps all lamps current while the app is in use. Searches once at the start if any is missing.
    func run(every interval: Duration = .seconds(10)) async {
        isInUse = true
        sortPresets()
        store.renewKeys(for: entries.map(\.lamp))
        connectUnconfigured()
        await refresh()
        if entries.contains(where: { !$0.model.isReachable }) { await search() }
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    func refresh() async { await refresh(entries) }

    private func refresh(_ entries: [Entry]) async {
        runningRefreshes += 1
        defer {
            runningRefreshes -= 1
            lampsChanged()
            saveStates()
        }
        await withTaskGroup(of: Void.self) { group in
            for entry in entries where entry.model.isConfigured {
                group.addTask { await entry.model.refresh() }
            }
        }
    }

    /// Closes all connections, so that other apps can reach the lamps.
    func suspend() async {
        isInUse = false
        if runningCommands == 0 { await disconnect() }
    }

    private func disconnect() async {
        sortPresets()
        for entry in entries { await entry.model.suspend() }
        saveStates()
    }

    private func saveStates() {
        let states = entries.compactMap { entry in entry.model.confirmed.map { (entry.id, $0) } }
        store.saveStates(Dictionary(uniqueKeysWithValues: states))
    }

    // MARK: - Searching

    /// Looks for every lamp that can't be reached at its last known address.
    func search() async {
        needsSearch = true
        guard !isSearching else { return }
        isSearching = true
        defer { isSearching = false }
        while needsSearch, !Task.isCancelled {
            needsSearch = false
            // Lamps in power saving can miss the first attempt.
            for _ in 0..<2 where entries.contains(where: { !$0.model.isReachable }) {
                await searchOnce()
            }
        }
    }

    private func searchOnce() async {
        let missing = entries.filter { !$0.model.isReachable }
        let keys = missing.compactMap { entry in key(for: entry).map { (entry: entry, key: $0) } }
        let known = Set(entries.filter(\.model.isReachable).compactMap(\.lamp.host))
        guard !keys.isEmpty else { return }
        do {
            let hosts = try await finder.candidates(excluding: known)
            searchError = nil
            await withTaskGroup(of: (Entry, String)?.self) { [finder] group in
                for host in hosts {
                    // The lamp that was last seen at this address is the most likely one.
                    let ordered = keys.filter { $0.entry.lamp.host == host } + keys.filter { $0.entry.lamp.host != host }
                    let attempts = ordered.map { ($0.entry, $0.key) }
                    group.addTask {
                        for (entry, key) in attempts where !Task.isCancelled {
                            if await finder.accepts(key, host: host) { return (entry, host) }
                        }
                        return nil
                    }
                }
                for await case let (entry, host)? in group where entries.contains(where: { $0 === entry }) {
                    entry.lamp.host = host
                    save()
                    connect(entry)
                    await entry.model.refresh()
                }
            }
        } catch {
            if !Task.isCancelled { searchError = error as? TuyaError }
        }
    }

    // MARK: - Editing

    /// Adds new lamps and updates the keys of known ones. Names the user has changed are kept.
    func add(_ lamps: LampImport) throws {
        for new in lamps.lamps {
            let room = roomID(named: new.room)
            if let entry = entries.first(where: { $0.lamp.deviceID == new.deviceID }) {
                try store.keys.setKey(new.key, for: entry.id)
                connect(entry)
            } else if let entry = entries.first(where: {
                $0.lamp.deviceID.isEmpty && (try? store.keys.key(for: $0.id)) == new.key
            }) {
                // Added by hand before: the key shows that it is the same lamp.
                entry.lamp.deviceID = new.deviceID
                entry.lamp.name = new.name
                entry.lamp.room = room
            } else {
                let lamp = SavedLamp(deviceID: new.deviceID, name: new.name, room: room)
                try store.keys.setKey(new.key, for: lamp.id)
                entries.append(Entry(lamp: lamp))
            }
        }
        save()
    }

    /// Adds a lamp or changes an existing one. `newKey` nil keeps the saved key.
    func update(_ lamp: SavedLamp, newKey: String?) throws {
        if let newKey { try store.keys.setKey(newKey, for: lamp.id) }
        if let entry = entries.first(where: { $0.id == lamp.id }) {
            let isMoved = entry.lamp.host != lamp.host
            entry.lamp = lamp
            if isMoved || newKey != nil { connect(entry) }
        } else {
            let entry = Entry(lamp: lamp)
            entries.append(entry)
            connect(entry)
        }
        save()
    }

    func remove(_ entry: Entry) throws {
        try store.keys.deleteKey(for: entry.id)
        entries.removeAll { $0 === entry }
        save()
        Task { await entry.model.suspend() }
    }

    // MARK: - Helpers

    private func save() {
        addMissingRooms()
        store.saveRooms(savedRooms)
        store.saveLamps(entries.map(\.lamp))
    }

    private func key(for entry: Entry) -> LocalKey? {
        (try? store.keys.key(for: entry.id)).flatMap { try? LocalKey($0) }
    }

    /// The keys can't be read before the device has been unlocked for the first time.
    private func connectUnconfigured() {
        entries.filter { !$0.model.isConfigured }.forEach(connect)
    }

    private func connect(_ entry: Entry) {
        guard let host = entry.lamp.host, let key = key(for: entry) else { return }
        entry.model.connect(to: makeClient(host, key))
    }
}

extension String {
    /// Whether both sound the same to Siri.
    func isSameName(as other: String) -> Bool {
        compare(other, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
