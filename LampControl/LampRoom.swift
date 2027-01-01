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
    var looks: [Look] { lamps.map { Look($0.state) } }

    /// The most that any of the lamps does.
    var kind: Look.Kind {
        let kinds = looks.map(\.kind)
        return kinds.contains(.moving) ? .moving : kinds.contains(.gradient) ? .gradient : .solid
    }

    /// Whether all lamps show the same colors.
    var isUniform: Bool { looks.allSatisfy { $0.tints == looks[0].tints } }

    var lights: [Light] { lamps.map { Light($0.state) } }

    func isShowing(_ preset: Preset) -> Bool {
        lamps.allSatisfy(\.state.isOn) && preset.matches(looks)
    }

    /// Whether any lamp is on and the colors are the preset's. Lamps that are off remember theirs.
    func isLit(with preset: Preset) -> Bool { isOn && preset.matches(looks) }

    /// Like `isLit`, but by what was last known of the lamps, including those that don't answer now.
    func wasLit(with preset: Preset) -> Bool {
        let states = entries.compactMap(\.model.state)
        return states.contains(where: \.isOn) && preset.matches(states.map { Look($0) })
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
        show(lamps.indices.map(preset.look), brightness: brightness)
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

    /// Single colors move on to the next lamp; gradients are turned upside down, on the lamps at `indices`.
    func swapColors(at indices: [Int]) {
        guard kind == .solid else { return change(at: indices) { $0.tints.reverse() } }
        let looks = looks
        guard looks.count > 1 else { return }
        show(Array(looks[1...] + looks[..<1]))
    }

    /// Shows random colors of the kind the room shows already. Lamps with the same gradient get the same one again.
    func surprise(_ mood: Mood) {
        let looks = looks, isUniform = isUniform
        guard kind != .solid else { return show(mood.tints(count: looks.count).map { Look([$0]) }) }
        func random(like look: Look) -> Look { Look(mood.tints(count: max(look.tints.count, 2)), speed: look.speed) }
        let shared = looks.first.map(random)
        show(looks.map { look in isUniform ? shared ?? look : random(like: look) })
    }

    /// Changes one color of the lamps at these indices among the `reachable` ones.
    func setTint(_ tint: Preset.Tint, point: Int = 0, at indices: [Int]) {
        change(at: indices) { if $0.tints.indices.contains(point) { $0.tints[point] = tint } }
    }

    /// Puts a color between the last two, so that the gradient looks almost the same at first.
    func addTint(at indices: [Int]) {
        change(at: indices) { look in
            let count = look.tints.count
            guard (2..<Look.maximumTints).contains(count) else { return }
            look.tints.insert(look.tints[count - 2].blended(with: look.tints[count - 1], part: 0.5), at: count - 1)
        }
    }

    func removeTint(_ point: Int, at indices: [Int]) {
        change(at: indices) { if $0.tints.count > 2, $0.tints.indices.contains(point) { $0.tints.remove(at: point) } }
    }

    /// All moving lamps have the same speed.
    func setSpeed(_ speed: Int) {
        change(at: Array(looks.indices)) { if $0.kind == .moving { $0.speed = speed } }
    }

    /// Gives all lamps the look of the first.
    func unify() {
        let looks = looks
        guard let first = looks.first else { return }
        show(looks.map { _ in first })
    }

    /// Keeps the colors as far as possible: single colors become one gradient on all lamps, and the other way around.
    func setKind(_ kind: Look.Kind) {
        let looks = looks
        guard looks.contains(where: { $0.kind != kind }) else { return }
        let speed = kind == .moving ? looks.compactMap(\.speed).first ?? Look.usualSpeed : nil
        if kind == .solid {
            show(looks.enumerated().map { index, look in Look([look.tints[isUniform ? index % look.tints.count : 0]]) })
        } else if self.kind == .solid {
            var tints: [Preset.Tint] = []
            for look in looks where !tints.contains(look.tints[0]) { tints.append(look.tints[0]) }
            show(looks.map { _ in Look(Self.gradient(of: tints), speed: speed) })
        } else {
            show(looks.map { Look($0.kind == .solid ? Self.gradient(of: $0.tints) : $0.tints, speed: speed) })
        }
    }

    /// At most as many as a gradient can have, and a second one next to a single color.
    private static func gradient(of tints: [Preset.Tint]) -> [Preset.Tint] {
        guard tints.count == 1 else { return Array(tints.prefix(Look.maximumTints)) }
        return tints + [Preset.Tint(hue: (tints[0].hue + 300) % 360, saturation: max(tints[0].saturation, 700))]
    }

    /// If any lamp of the room is off, all are turned on.
    private func change(at indices: [Int], _ update: (inout Look) -> Void) {
        var looks = looks
        for index in indices where looks.indices.contains(index) { update(&looks[index]) }
        guard lamps.allSatisfy(\.state.isOn) else { return show(looks) }
        for index in indices where looks.indices.contains(index) {
            lamps[index].model.show(looks[index], brightness: lamps[index].state.brightness)
        }
    }

    private func show(_ looks: [Look], brightness: Int? = nil) {
        let brightness = brightness ?? self.brightness
        for (lamp, look) in zip(lamps, looks) { lamp.model.show(look, brightness: brightness) }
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
