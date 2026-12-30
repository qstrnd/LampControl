import Foundation
import TuyaLAN

/// How often each preset was used, by room.
typealias PresetUses = [SavedRoom.ID: [Preset.ID: Int]]

/// A set of colors for the lamps of a room. Presets are shared by all rooms and leave brightness alone.
struct Preset: Codable, Equatable, Identifiable, Sendable {
    struct Tint: Codable, Equatable, Sendable {
        /// Degrees, 0...360.
        var hue: Int
        /// 0...1000.
        var saturation: Int

        init(hue: Int, saturation: Int) {
            self.hue = hue
            self.saturation = saturation
        }

        init(_ color: LampColor) {
            self.init(hue: color.hue, saturation: color.saturation)
        }
    }

    var id = UUID().uuidString
    var name: String
    /// One per lamp. A room with more lamps repeats them.
    var tints: [Tint]

    func tint(at index: Int) -> Tint { tints[index % tints.count] }

    /// Whether lamps with these tints show the preset, in any order: swapping colors keeps it.
    func matches(_ shown: [Tint]) -> Bool {
        guard !shown.isEmpty else { return false }
        return Self.sorted(shown) == Self.sorted(shown.indices.map(tint))
    }

    private static func sorted(_ tints: [Tint]) -> [Tint] {
        tints
            // White has no hue, and 360° is 0°.
            .map { Tint(hue: $0.saturation == 0 ? 0 : $0.hue % 360, saturation: $0.saturation) }
            .sorted { ($0.hue, $0.saturation) < ($1.hue, $1.saturation) }
    }

    /// Like a warm light bulb.
    static let evening = Preset(id: "evening", name: "Evening", tints: [Tint(hue: 34, saturation: 650)])

    /// What a new installation starts with. With the button to save colors, they fill two rows on an iPhone.
    static let starters = [
        Preset(id: "white", name: "Daylight", tints: [Tint(hue: 0, saturation: 0)]),
        evening,
        Preset(id: "candle", name: "Candle", tints: [Tint(hue: 28, saturation: 800), Tint(hue: 12, saturation: 950)]),
        Preset(id: "lavender", name: "Lavender", tints: [Tint(hue: 265, saturation: 450), Tint(hue: 300, saturation: 400)]),
        Preset(id: "citrus", name: "Citrus", tints: [Tint(hue: 50, saturation: 950), Tint(hue: 90, saturation: 850)]),
        Preset(id: "neon", name: "Neon", tints: [Tint(hue: 320, saturation: 950), Tint(hue: 190, saturation: 1000)]),
        Preset(id: "ember", name: "Ember", tints: [Tint(hue: 8, saturation: 1000), Tint(hue: 40, saturation: 900)]),
    ]

    /// What earlier versions started with and this one doesn't.
    static let formerStarters = [
        Preset(id: "sunset", name: "Sunset", tints: [Tint(hue: 25, saturation: 950), Tint(hue: 330, saturation: 750)]),
        Preset(id: "lagoon", name: "Lagoon", tints: [Tint(hue: 180, saturation: 850), Tint(hue: 245, saturation: 800)]),
        Preset(id: "berry", name: "Berry", tints: [Tint(hue: 350, saturation: 900), Tint(hue: 275, saturation: 800)]),
    ]
}
