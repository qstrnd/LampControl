import Foundation
import TuyaLAN

/// The lamps of one room, controlled together.
///
/// Only lamps that can be reached take part; one without power doesn't take a color from a preset.
@MainActor
struct LampRoom: Identifiable {
    let id: String
    /// Sorted by name.
    let entries: [LampHome.Entry]

    let name: String

    init(_ room: SavedRoom, entries: [LampHome.Entry]) {
        id = room.id
        name = room.name
        self.entries = entries
    }

    /// The lamps that take part, with their states.
    private var lamps: [(model: LampModel, state: LampState)] {
        entries.compactMap { entry in
            entry.model.isReachable ? entry.model.state.map { (entry.model, $0) } : nil
        }
    }

    var reachable: [LampHome.Entry] { entries.filter(\.model.isReachable) }
    /// Lamps that worked before but don't answer now.
    var failing: [LampHome.Entry] { entries.filter { $0.model.state != nil && $0.model.error != nil } }

    var isOn: Bool { lamps.contains { $0.state.isOn } }

    /// The average of the lamps that are on, or of all if none is.
    var brightness: Int {
        let on = lamps.filter(\.state.isOn)
        let values = (on.isEmpty ? lamps : on).map(\.state.brightness)
        return values.isEmpty ? 0 : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    /// What the reachable lamps show, or would show when on.
    var tints: [Preset.Tint] {
        lamps.map { Preset.Tint($0.state.shownColor) }
    }

    var lights: [Light] { lamps.map { Light($0.state) } }

    func isShowing(_ preset: Preset) -> Bool {
        lamps.allSatisfy(\.state.isOn) && preset.matches(tints)
    }

    // MARK: - Changing

    /// The lamps remember their colors and brightness while they are off.
    func setPower(_ isOn: Bool) {
        for lamp in lamps { lamp.model.setPower(isOn) }
    }

    func setBrightness(_ brightness: Int) {
        for lamp in lamps { lamp.model.setBrightness(brightness) }
    }

    /// Keeps the room's brightness if none is given.
    func apply(_ preset: Preset, brightness: Int? = nil) {
        show(lamps.indices.map(preset.tint), brightness: brightness)
    }

    func perform(_ step: RoomStep, preset: Preset?) {
        if !step.isOn {
            setPower(false)
        } else if let preset {
            apply(preset, brightness: step.brightness)
        } else if let brightness = step.brightness {
            setBrightness(brightness)
        } else {
            setPower(true)
        }
    }

    /// Gives every lamp the color of the next one.
    func swapColors() {
        let tints = tints
        guard tints.count > 1 else { return }
        show(Array(tints[1...] + tints[..<1]))
    }

    /// Shows random colors.
    func surprise(_ mood: Mood) {
        show(mood.tints(count: lamps.count))
    }

    /// Changes one of the `reachable` lamps; the room's others are turned on with it.
    func setTint(_ tint: Preset.Tint, at index: Int) {
        var tints = tints
        guard tints.indices.contains(index) else { return }
        guard lamps.allSatisfy(\.state.isOn) else {
            tints[index] = tint
            return show(tints)
        }
        lamps[index].model.setHue(tint.hue, saturation: tint.saturation)
    }

    private func show(_ tints: [Preset.Tint], brightness: Int? = nil) {
        let brightness = brightness ?? self.brightness
        for (lamp, tint) in zip(lamps, tints) {
            lamp.model.show(hue: tint.hue, saturation: tint.saturation, brightness: brightness)
        }
    }

    // MARK: - Names

    /// The lamps' names without the words they all start with: "Lamp TV Left", "Lamp TV Right" → "Left", "Right".
    static func shortNames(_ names: [String]) -> [String] {
        let words = names.map { $0.split(separator: " ").map(String.init) }
        guard names.count > 1, let first = words.first else { return names }
        var common = 0
        while words.allSatisfy({ $0.count > common + 1 && $0[common] == first[common] }) { common += 1 }
        return words.map { $0[common...].joined(separator: " ") }
    }

    /// One character for each name, or numbers where those would be the same.
    static func initials(_ names: [String]) -> [String] {
        let letters = shortNames(names).map { String($0.prefix(1)).uppercased() }
        return Set(letters).count == letters.count ? letters : names.indices.map { String($0 + 1) }
    }
}
