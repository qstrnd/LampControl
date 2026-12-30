import Observation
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

        fileprivate init(lamp: SavedLamp) {
            self.lamp = lamp
            id = lamp.id
            model = LampModel()
        }
    }

    private(set) var entries: [Entry] = []
    /// Shared by all rooms.
    private(set) var presets: [Preset] = []
    private(set) var isSearching = false
    /// Why the last search could not run, for example without local network access.
    private(set) var searchError: TuyaError?

    @ObservationIgnored private let store: LampStore
    @ObservationIgnored private let finder: any LampFinding
    @ObservationIgnored private let makeClient: (String, LocalKey) -> any LampControlling
    /// Lamps added while a search is running need another one.
    @ObservationIgnored private var needsSearch = false

    init(
        store: LampStore = LampStore(),
        finder: any LampFinding = NetworkFinder(),
        makeClient: @escaping (String, LocalKey) -> any LampControlling = { LampClient(host: $0, localKey: $1) }
    ) {
        self.store = store
        self.finder = finder
        self.makeClient = makeClient
        entries = store.loadLamps().map(Entry.init)
        presets = store.loadPresets()
        entries.forEach(connect)
    }

    /// Sorted by name; lamps without a room come last.
    var rooms: [LampRoom] {
        Dictionary(grouping: entries, by: \.lamp.room)
            .map { name, entries in
                LampRoom(name: name, entries: entries.sorted {
                    $0.lamp.name.localizedStandardCompare($1.lamp.name) == .orderedAscending
                })
            }
            .sorted { $1.id.isEmpty || !$0.id.isEmpty && $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    // MARK: - Rooms

    func turnAllOff() {
        rooms.forEach { $0.setPower(false) }
    }

    /// Turns this room on and all others off.
    func turnOnOnly(_ room: LampRoom) {
        rooms.forEach { $0.setPower($0.id == room.id) }
    }

    // MARK: - Presets

    func addPreset(named name: String, from room: LampRoom) {
        guard !room.tints.isEmpty else { return }
        presets.append(Preset(name: name, tints: room.tints))
        store.savePresets(presets)
    }

    func rename(_ preset: Preset, to name: String) {
        change(preset) { $0.name = name }
    }

    /// Replaces the preset's colors with the ones the room shows.
    func update(_ preset: Preset, from room: LampRoom) {
        guard !room.tints.isEmpty else { return }
        change(preset) { $0.tints = room.tints }
    }

    func delete(_ preset: Preset) {
        presets.removeAll { $0.id == preset.id }
        store.savePresets(presets)
    }

    private func change(_ preset: Preset, _ update: (inout Preset) -> Void) {
        guard let index = presets.firstIndex(where: { $0.id == preset.id }) else { return }
        update(&presets[index])
        store.savePresets(presets)
    }

    // MARK: - Running

    /// Keeps all lamps current while the app is in use. Searches once at the start if any is missing.
    func run(every interval: Duration = .seconds(10)) async {
        await refresh()
        if entries.contains(where: { !$0.model.isReachable }) { await search() }
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    func refresh() async {
        await withTaskGroup(of: Void.self) { group in
            for entry in entries where entry.model.isConfigured {
                group.addTask { await entry.model.refresh() }
            }
        }
    }

    /// Closes all connections, so that other apps can reach the lamps.
    func suspend() async {
        for entry in entries { await entry.model.suspend() }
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
            if let entry = entries.first(where: { $0.lamp.deviceID == new.deviceID }) {
                try store.keys.setKey(new.key, for: entry.id)
                connect(entry)
            } else if let entry = entries.first(where: {
                $0.lamp.deviceID.isEmpty && (try? store.keys.key(for: $0.id)) == new.key
            }) {
                // Added by hand before: the key shows that it is the same lamp.
                entry.lamp.deviceID = new.deviceID
                entry.lamp.name = new.name
                entry.lamp.room = new.room
            } else {
                let lamp = SavedLamp(deviceID: new.deviceID, name: new.name, room: new.room)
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
        store.saveLamps(entries.map(\.lamp))
    }

    private func key(for entry: Entry) -> LocalKey? {
        (try? store.keys.key(for: entry.id)).flatMap { try? LocalKey($0) }
    }

    private func connect(_ entry: Entry) {
        guard let host = entry.lamp.host, let key = key(for: entry) else { return }
        entry.model.connect(to: makeClient(host, key))
    }
}
