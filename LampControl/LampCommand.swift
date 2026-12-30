import Foundation

/// A room the user has set up. Lamps refer to it by ID, so it can be renamed.
struct SavedRoom: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var name: String
}

/// What happens to one room, for example as a part of a command.
struct RoomStep: Codable, Equatable, Sendable {
    var roomID: String
    var isOn: Bool
    /// Nil keeps the colors.
    var presetID: String?
    /// 0...1000. Nil keeps the brightness.
    var brightness: Int?
}

/// Something the user has made up to say to Siri. It changes any number of rooms at once.
struct LampCommand: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var name = ""
    /// Other names Siri understands.
    var synonyms: [String] = []
    /// What Siri answers. Empty for the standard answer.
    var reply = ""
    /// At most one per room; all other rooms stay as they are.
    var steps: [RoomStep] = []
}

/// Why nothing could be changed, in words Siri can say.
enum CommandError: LocalizedError, CustomLocalizedStringResourceConvertible {
    case noAnswer
    case noLocalNetwork
    case nothingToDo

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noAnswer: "The lamps don't answer. Check that they have power and that you are at home on Wi-Fi."
        case .noLocalNetwork: "The app needs access to the local network. You can allow it in Settings."
        case .nothingToDo: "There are no lamps in this room any more."
        }
    }

    var errorDescription: String? { String(localized: localizedStringResource) }
}
