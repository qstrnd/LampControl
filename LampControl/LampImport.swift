import Foundation
import TuyaLAN

/// The lamps in an import code, which tools/import_code.py makes from TinyTuya's devices.json.
struct LampImport {
    struct Lamp {
        let deviceID: String
        let key: String
        let name: String
        let room: String
    }

    struct InvalidCode: LocalizedError {
        var errorDescription: String? { "This is not a lamp import code." }
    }

    let lamps: [Lamp]

    init(code: String) throws {
        struct Payload: Decodable {
            struct Item: Decodable { let id, key, name: String }
            let type: String
            let version: Int
            let lamps: [Item]
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(code.utf8)),
              payload.type == "lampcontrol", payload.version == 1, !payload.lamps.isEmpty,
              payload.lamps.allSatisfy({ !$0.id.isEmpty && (try? LocalKey($0.key)) != nil }) else {
            throw InvalidCode()
        }
        lamps = payload.lamps.map { item in
            // Smart Life names like "Bedroom | Lamp Left" contain the room.
            let parts = item.name.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return Lamp(
                deviceID: item.id, key: item.key,
                name: parts.last ?? "Lamp", room: parts.count == 2 ? parts[0] : "")
        }
    }
}
