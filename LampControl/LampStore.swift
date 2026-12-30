import Foundation
import TuyaLAN

/// Where local keys are kept, by `SavedLamp.id`.
protocol KeyStoring: Sendable {
    func key(for id: String) throws -> String?
    func setKey(_ key: String, for id: String) throws
    func deleteKey(for id: String) throws
}

struct KeychainKeys: KeyStoring {
    var service = "dev.lampcontrol.LampControl"

    private func item(_ id: String) -> KeychainItem { KeychainItem(service: service, account: "lamp-\(id)") }

    func key(for id: String) throws -> String? { try item(id).read() }
    func setKey(_ key: String, for id: String) throws { try item(id).write(key) }
    func deleteKey(for id: String) throws { try item(id).delete() }
}

/// Keeps the list of lamps in the user defaults, and their keys only in the key store.
struct LampStore {
    /// Nil keeps the list only as long as the app runs.
    var defaults: UserDefaults? = .standard
    var keys: any KeyStoring = KeychainKeys()
    /// The single lamp that earlier versions stored.
    var legacyKey = KeychainItem(service: "dev.lampcontrol.LampControl", account: "local-key")

    private static let lampsKey = "lamps"

    func loadLamps() -> [SavedLamp] {
        if let data = defaults?.data(forKey: Self.lampsKey) {
            return (try? JSONDecoder().decode([SavedLamp].self, from: data)) ?? []
        }
        return migrateLegacyLamp().map { [$0] } ?? []
    }

    func saveLamps(_ lamps: [SavedLamp]) {
        defaults?.set(try? JSONEncoder().encode(lamps), forKey: Self.lampsKey)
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
