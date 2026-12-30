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

    @Test func savesPresets() {
        #expect(store.loadPresets() == Preset.starters)
        let presets = [Preset(name: "Mine", tints: [Preset.Tint(hue: 10, saturation: 900)])]
        store.savePresets(presets)
        #expect(store.loadPresets() == presets)
        store.savePresets([])
        #expect(store.loadPresets().isEmpty)  // deleted starters stay deleted
    }

    @Test func startsEmpty() {
        #expect(store.loadLamps().isEmpty)
    }
}
