import Foundation

/// A lamp the user has added. Its local key is stored separately, in the Keychain.
struct SavedLamp: Codable, Equatable, Identifiable, Sendable {
    /// Made by the app; also names the Keychain item.
    var id = UUID().uuidString
    /// Tuya's ID. Empty if a lamp was added by hand without it.
    var deviceID = ""
    var name = ""
    /// The ID of a `SavedRoom`, or empty.
    var room = ""
    /// The last known IP address. Nil until the lamp has been found.
    var host: String?
}
