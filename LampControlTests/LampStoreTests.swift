import Foundation
import Testing
@testable import LampControl

/// Uses the real Keychain and defaults under a unique name; both are cleaned up afterwards.
@MainActor
final class LampStoreTests {
    private let id = "test-\(UUID().uuidString)"
    private let store: LampStore
    private let key = "0123456789abcdeF"

    init() {
        store = LampStore(
            defaults: UserDefaults(suiteName: id), keys: KeychainKeys(service: id),
            legacyKey: KeychainItem(service: id, account: "local-key"))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: id)
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: id] as CFDictionary)
    }

    @Test func savesLampsWithoutTheirKeys() throws {
        let lamps = [SavedLamp(deviceID: "a", name: "Left", room: "Bedroom", host: "10.0.0.2"), SavedLamp(name: "New")]
        for lamp in lamps { try store.keys.setKey(key, for: lamp.id) }
        store.saveLamps(lamps)
        #expect(store.loadLamps() == lamps)
        let stored = try #require(store.defaults?.data(forKey: "lamps"))
        #expect(!String(decoding: stored, as: UTF8.self).contains(key))
    }

    @Test func remembersTheLampsThatWereOn() {
        #expect(store.loadLastOn().isEmpty)
        store.saveLastOn(["a", "b"])
        #expect(store.loadLastOn() == ["a", "b"])
    }

    @Test func keysAreSeparateReplaceableAndDeletable() throws {
        try store.keys.setKey(key, for: "a")
        try store.keys.setKey("another-16b-key!", for: "b")
        try store.keys.setKey("replaced-16b-key", for: "a")
        #expect(try store.keys.key(for: "a") == "replaced-16b-key")
        try store.keys.deleteKey(for: "a")
        try store.keys.deleteKey(for: "a")
        #expect(try store.keys.key(for: "a") == nil)
        #expect(try store.keys.key(for: "b") == "another-16b-key!")
    }

    @Test func takesOverTheLampOfTheFirstVersion() throws {
        let defaults = try #require(store.defaults)
        defaults.set("192.168.1.80", forKey: "lampHost")
        try store.legacyKey.write(key)

        let lamp = try #require(store.loadLamps().first)
        #expect(lamp.host == "192.168.1.80")
        #expect(try store.keys.key(for: lamp.id) == key)
        #expect(try store.legacyKey.read() == nil)
        #expect(defaults.string(forKey: "lampHost") == nil)
        #expect(store.loadLamps() == [lamp])
    }

    @Test func startsWithTheLastStateOfTheLamps() async throws {
        let network = FakeNetwork()
        await network.place(key: key, at: "10.0.0.1")
        func launch() -> LampHome {
            LampHome(store: store, finder: network) { host, _ in FakeClient(host: host, network: network) }
        }
        let first = launch()
        try first.update(SavedLamp(name: "Left", room: "Bedroom", host: "10.0.0.1"), newKey: key)
        #expect(try #require(first.rooms.first).reachable.isEmpty)  // nothing is known yet
        await first.refresh()
        try #require(first.rooms.first).setBrightness(700)
        await first.suspend()

        let second = launch()
        let room = try #require(second.rooms.first)
        #expect(room.isOn && room.brightness == 700)  // before any contact with the lamp
        await network.remove("10.0.0.1")
        await second.refresh()
        #expect(room.reachable.isEmpty && !second.isOn)
    }

    @Test func readsPresetsSavedBeforeGradientsAndAddsTheNewOnes() throws {
        let defaults = try #require(store.defaults)
        let old = #"[{"id":"x","name":"Sunset","tints":[{"hue":25,"saturation":950},{"hue":330,"saturation":750}]}]"#
        defaults.set(Data(old.utf8), forKey: "presets")
        defaults.set(true, forKey: "startersUpdated")
        let presets = store.loadPresets()
        #expect(presets[0] == Preset(id: "x", name: "Sunset", tints: [.init(hue: 25, saturation: 950), .init(hue: 330, saturation: 750)]))
        #expect(presets.dropFirst().map(\.name) == ["Sunset Gradient", "Afterglow", "Lagoon", "Aurora"])
        #expect(presets.dropFirst().map(\.looks) == Preset.gradients.map(\.looks))

        #expect(store.loadPresets() == presets)
        store.savePresets(Array(presets.prefix(2)))  // deleted ones don't come back
        #expect(store.loadPresets() == Array(presets.prefix(2)))
    }

    /// A bedroom and a study with one lamp each, and a clock that only moves when told to.
    private final class Launcher {
        let network = FakeNetwork()
        var now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 20))!
        func wait(minutes: Double) { now.addTimeInterval(minutes * 60) }

        @MainActor func launch(_ store: LampStore) -> LampHome {
            LampHome(
                store: store, finder: network,
                makeClient: { [network] host, _ in FakeClient(host: host, network: network) }, now: { self.now })
        }

        @MainActor func install(_ store: LampStore, key: String) async throws -> LampHome {
            let home = launch(store)
            for (host, room) in [("10.0.0.1", "Bedroom"), ("10.0.0.2", "Study")] {
                await network.place(key: key, at: host)
                try home.update(SavedLamp(name: "Lamp", room: room, host: host), newKey: key)
            }
            await home.refresh()
            return home
        }
    }

    @Test func sortsPresetsByUseInEachRoom() async throws {
        let launcher = Launcher()
        let home = try await launcher.install(store, key: key)
        let bedroom = try #require(home.rooms.first), study = try #require(home.rooms.last)
        let usual = home.presets
        let neon = try #require(usual.first { $0.id == "neon" }), candle = try #require(usual.first { $0.id == "candle" })

        home.apply(candle, in: bedroom)
        launcher.wait(minutes: 2)  // just tried
        home.apply(neon, in: bedroom)
        await home.suspend()
        #expect(home.presets(for: bedroom) == usual)
        launcher.wait(minutes: 60)

        // The app was quit meanwhile, and the lamps don't even have to answer.
        let next = launcher.launch(store)
        #expect(next.sortsPresets && next.presets(for: bedroom).first == neon)
        #expect(next.presets(for: study) == usual)

        // As Siri does; also sorts.
        launcher.wait(minutes: 24 * 60)
        try await next.perform([RoomStep(roomID: bedroom.id, isOn: true, presetID: "candle")])
        launcher.wait(minutes: 15)
        await next.refresh()
        #expect(next.presets(for: bedroom).first == neon)  // doesn't move while in use
        await next.suspend()
        #expect(next.presets(for: bedroom).first == candle)

        next.sortsPresets = false
        #expect(next.presets(for: bedroom) == usual)
        #expect(!launcher.launch(store).sortsPresets)
        next.sortsPresets = true
        next.delete(neon)
        #expect(launcher.launch(store).presets(for: bedroom).first == candle)
    }

    @Test func countsAPresetThatComesBackWhenTurningOn() async throws {
        let launcher = Launcher()
        let home = try await launcher.install(store, key: key)
        let bedroom = try #require(home.rooms.first)
        let neon = try #require(home.presets.first { $0.id == "neon" })
        home.apply(neon, in: bedroom)
        #expect(home.shownPresets == ["Bedroom": "neon"])
        bedroom.setPower(false)
        home.lampsChanged()  // as the screen does
        #expect(home.shownPresets.isEmpty)
        launcher.wait(minutes: 60)
        await home.suspend()
        #expect(home.presets(for: bedroom).first != neon)

        try await home.perform([RoomStep(roomID: bedroom.id, isOn: true)])
        launcher.wait(minutes: 60)
        try await home.perform([RoomStep(roomID: bedroom.id, isOn: false)])
        #expect(home.presets(for: bedroom).first == neon)
    }

    @Test func aLampThatStopsAnsweringKeepsItsPreset() async throws {
        let launcher = Launcher()
        let home = try await launcher.install(store, key: key)
        let bedroom = try #require(home.rooms.first)
        let neon = try #require(home.presets.first { $0.id == "neon" })
        home.apply(neon, in: bedroom)
        await bedroom.entries[0].model.finishSending()
        launcher.wait(minutes: 5)
        await launcher.network.remove("10.0.0.1")
        await home.refresh()
        #expect(bedroom.reachable.isEmpty)
        launcher.wait(minutes: 5)
        await home.suspend()
        #expect(home.presets(for: bedroom).first == neon)
    }

    @Test func aPresetThatNeverReachedTheLampDoesNotCount() async throws {
        let launcher = Launcher()
        let home = try await launcher.install(store, key: key)
        let bedroom = try #require(home.rooms.first)
        let usual = home.presets
        await launcher.network.remove("10.0.0.1")
        home.apply(try #require(usual.first { $0.id == "neon" }), in: bedroom)
        await bedroom.entries[0].model.finishSending()
        home.lampsChanged()  // as the screen does
        launcher.wait(minutes: 60)
        await home.suspend()
        #expect(home.presets(for: bedroom) == usual)
    }

    /// The lamp answers, but the command's change fails.
    @Test func aCommandThatFailsDoesNotCount() async throws {
        let launcher = Launcher()
        let home = try await launcher.install(store, key: key)
        let bedroom = try #require(home.rooms.first)
        let usual = home.presets
        await launcher.network.lamp(at: "10.0.0.1")?.failChanges()
        _ = try? await home.perform([RoomStep(roomID: bedroom.id, isOn: true, presetID: "neon")])
        launcher.wait(minutes: 60)
        await home.suspend()
        #expect(home.presets(for: bedroom) == usual)
    }

    @Test func takesOverTheTapsOfEarlierVersionsOnce() throws {
        let defaults = try #require(store.defaults)
        defaults.set(try JSONEncoder().encode(["A": ["neon": 4, "candle": 2]]), forKey: "presetUses")
        let now = Date()
        let history = store.loadPresetHistory(now: now)
        #expect(history.points(of: "neon", in: "A", at: now) > history.points(of: "candle", in: "A", at: now))
        #expect(defaults.data(forKey: "presetUses") == nil)
        #expect(store.loadPresetHistory(now: now.addingTimeInterval(1000)) == history)
    }

    @Test func savesPresets() {
        #expect(store.loadPresets() == Preset.starters)
        let presets = [Preset(name: "Mine", tints: [Preset.Tint(hue: 10, saturation: 900)])]
        store.savePresets(presets)
        #expect(store.loadPresets() == presets)
        store.savePresets([])
        #expect(store.loadPresets().isEmpty)  // deleted starters stay deleted
    }

    /// Added at the end, after the user's own.
    private let gradients = Preset.gradients.map(\.name)

    @Test func updatesThePresetsOfTheFirstVersionOnce() throws {
        let defaults = try #require(store.defaults)
        let mine = Preset(name: "Mine", tints: [Preset.Tint(hue: 10, saturation: 900)])
        let old = [mine, Preset(id: "white", name: "White", tints: [Preset.Tint(hue: 0, saturation: 0)])]
        defaults.set(try JSONEncoder().encode(old), forKey: "presets")
        #expect(store.loadPresets().map(\.name) == ["Mine", "Daylight", "Evening", "Lavender", "Citrus", "Neon", "Ember"] + gradients)
        store.savePresets([mine])
        #expect(store.loadPresets() == [mine])
    }

    @Test func replacesTheStartersOfEarlierVersionsOnce() throws {
        let defaults = try #require(store.defaults)
        let mine = Preset(name: "Mine", tints: [Preset.Tint(hue: 10, saturation: 900)])
        func save(_ presets: [Preset]) throws {
            defaults.set(try JSONEncoder().encode(presets), forKey: "presets")
            defaults.set(true, forKey: "eveningPresetAdded")
            defaults.removeObject(forKey: "startersUpdated")
        }
        let kept = Array(Preset.starters.prefix(3)), former = Preset.formerStarters
        try save(kept + former + [mine])
        let updated = Preset.starters.dropLast(Preset.gradients.count) + [mine] + Preset.gradients
        #expect(store.loadPresets() == updated)
        #expect(store.loadPresets() == updated)

        // Changed presets, those of commands and earlier deletions are respected.
        var changed = former[0]
        changed.name = "Ours"
        store.saveCommands([LampCommand(name: "Movie", steps: [RoomStep(roomID: "A", isOn: true, presetID: "berry")])])
        try save([kept[0], changed, former[1], former[2]])
        #expect(store.loadPresets().map(\.name) == ["Daylight", "Ours", "Berry", "Lavender", "Citrus", "Neon", "Ember"])
    }

    @Test func savesRoomsAndCommands() {
        let rooms = [SavedRoom(name: "Study"), SavedRoom(id: "Bedroom", name: "Guest Room")]
        let commands = [LampCommand(name: "Movie", synonyms: ["Film"], reply: "Enjoy", steps: [
            RoomStep(roomID: "Bedroom", isOn: true, presetID: "sunset", brightness: 300)])]
        store.saveRooms(rooms)
        store.saveCommands(commands)
        #expect(store.loadRooms() == rooms)
        #expect(store.loadCommands() == commands)
    }

    @Test func takesOverRoomsThatWereOnlyNames() {
        store.saveLamps([SavedLamp(name: "A", room: "Living Room"), SavedLamp(name: "B", room: "Bedroom"), SavedLamp(name: "C")])
        let home = LampHome(store: store)
        #expect(home.rooms.map(\.name) == ["Bedroom", "Living Room", "Other"])
        #expect(home.savedRooms.map(\.id) == ["Bedroom", "Living Room"])
    }

    @Test func keysOfEarlierVersionsBecomeReadableForSiri() throws {
        let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: id, kSecAttrAccount: "lamp-a"]
        let old: [CFString: Any] = [kSecValueData: Data(key.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        #expect(SecItemAdd(item.merging(old) { $1 } as CFDictionary, nil) == errSecSuccess)

        store.renewKeys(for: [SavedLamp(id: "a")])

        var result: CFTypeRef?
        SecItemCopyMatching(item.merging([kSecReturnAttributes: true]) { $1 } as CFDictionary, &result)
        let attributes = try #require(result as? [CFString: Any])
        #expect(attributes[kSecAttrAccessible] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(try store.keys.key(for: "a") == key)
    }

    @Test func startsEmpty() {
        #expect(store.loadLamps().isEmpty)
    }
}
