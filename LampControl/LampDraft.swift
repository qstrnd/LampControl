import Foundation
import TuyaLAN

/// What the user has typed while adding or editing a lamp.
struct LampDraft {
    var name = ""
    /// The room's ID, or empty.
    var room = ""
    /// May stay empty: the app then searches for the lamp.
    var host = ""
    var deviceID = ""
    /// Left empty to keep the saved key, which is never shown.
    var key = ""
    /// The lamp being edited, or nil for a new one.
    let original: SavedLamp?

    init(_ lamp: SavedLamp? = nil) {
        original = lamp
        guard let lamp else { return }
        name = lamp.name
        room = lamp.room
        host = lamp.host ?? ""
        deviceID = lamp.deviceID
    }

    /// The lamp to save, or nil while something is missing or invalid.
    var result: (lamp: SavedLamp, newKey: String?)? {
        guard hostProblem == nil, isKeyValid else { return nil }
        var lamp = original ?? SavedLamp()
        lamp.name = Self.trimmed(name).isEmpty ? "Lamp" : Self.trimmed(name)
        lamp.room = room
        lamp.host = address
        lamp.deviceID = Self.trimmed(deviceID)
        return (lamp, trimmedKey.isEmpty ? nil : trimmedKey)
    }

    var hostProblem: String? {
        Self.trimmed(host).isEmpty || address != nil ? nil : "Enter an address like 192.168.1.50."
    }

    var keyProblem: String? {
        trimmedKey.isEmpty || isKeyValid ? nil : "The local key has exactly 16 characters."
    }

    private var trimmedKey: String { Self.trimmed(key) }

    private var isKeyValid: Bool {
        trimmedKey.isEmpty ? original != nil : (try? LocalKey(trimmedKey)) != nil
    }

    /// The IPv4 address in its usual form. Number pads in some regions type a comma for the point.
    private var address: String? {
        let parts = Self.trimmed(host).replacing(",", with: ".").split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in
            part.allSatisfy { $0.isASCII && $0.isNumber } ? UInt8(part) : nil
        }
        guard parts.count == 4, numbers.count == 4 else { return nil }
        return numbers.map(String.init).joined(separator: ".")
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
