import Foundation
import TuyaLAN

/// How often each preset was used, by room.
typealias PresetUses = [SavedRoom.ID: [Preset.ID: Int]]

/// A set of colors or gradients for the lamps of a room. Presets are shared by all rooms and leave brightness alone.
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
    var looks: [Look]

    func look(at index: Int) -> Look { looks[index % looks.count] }

    /// Whether lamps with these looks show the preset, in any order: swapping colors keeps it.
    func matches(_ shown: [Look]) -> Bool {
        guard !shown.isEmpty else { return false }
        var expected = shown.indices.map(look)
        for look in shown {
            guard let index = expected.firstIndex(where: look.isLike) else { return false }
            expected.remove(at: index)
        }
        return true
    }

    /// Like a warm light bulb.
    static let evening = Preset(id: "evening", name: "Evening", tints: [Tint(hue: 34, saturation: 650)])

    /// What a new installation starts with. With the button to save colors, they fill three rows on an iPhone.
    static let starters = [
        Preset(id: "white", name: "Daylight", tints: [Tint(hue: 0, saturation: 0)]),
        evening,
        Preset(id: "candle", name: "Candle", tints: [Tint(hue: 28, saturation: 800), Tint(hue: 12, saturation: 950)]),
        Preset(id: "lavender", name: "Lavender", tints: [Tint(hue: 265, saturation: 450), Tint(hue: 300, saturation: 400)]),
        Preset(id: "citrus", name: "Citrus", tints: [Tint(hue: 50, saturation: 950), Tint(hue: 90, saturation: 850)]),
        Preset(id: "neon", name: "Neon", tints: [Tint(hue: 320, saturation: 950), Tint(hue: 190, saturation: 1000)]),
        Preset(id: "ember", name: "Ember", tints: [Tint(hue: 8, saturation: 1000), Tint(hue: 40, saturation: 900)]),
    ] + gradients

    /// The same on every lamp. Earlier versions didn't have them.
    static let gradients = [
        Preset(id: "sunset-gradient", name: "Sunset", looks: [Look([Tint(hue: 25, saturation: 950), Tint(hue: 330, saturation: 750)])]),
        Preset(id: "sunset-flow", name: "Afterglow", looks: [
            Look([Tint(hue: 25, saturation: 950), Tint(hue: 330, saturation: 750)], speed: Look.usualSpeed),
        ]),
        Preset(id: "lagoon-gradient", name: "Lagoon", looks: [Look([Tint(hue: 180, saturation: 850), Tint(hue: 245, saturation: 800)])]),
        Preset(id: "aurora-flow", name: "Aurora", looks: [
            Look([Tint(hue: 150, saturation: 850), Tint(hue: 215, saturation: 800), Tint(hue: 280, saturation: 750)], speed: 30),
        ]),
    ]

    /// What earlier versions started with and this one doesn't.
    static let formerStarters = [
        Preset(id: "sunset", name: "Sunset", tints: [Tint(hue: 25, saturation: 950), Tint(hue: 330, saturation: 750)]),
        Preset(id: "lagoon", name: "Lagoon", tints: [Tint(hue: 180, saturation: 850), Tint(hue: 245, saturation: 800)]),
        Preset(id: "berry", name: "Berry", tints: [Tint(hue: 350, saturation: 900), Tint(hue: 275, saturation: 800)]),
    ]
}

extension Preset {
    /// One color for each lamp.
    init(id: String = UUID().uuidString, name: String, tints: [Tint]) {
        self.init(id: id, name: name, looks: tints.map { Look([$0]) })
    }

    private enum CodingKeys: String, CodingKey { case id, name, looks, tints }

    /// Versions without gradients saved one tint for each lamp.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let looks = try values.decodeIfPresent([Look].self, forKey: .looks)
            ?? values.decode([Tint].self, forKey: .tints).map { Look([$0]) }
        self.init(
            id: try values.decode(String.self, forKey: .id), name: try values.decode(String.self, forKey: .name),
            looks: looks.filter { !$0.tints.isEmpty })
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(looks, forKey: .looks)
    }
}
