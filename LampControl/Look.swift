import TuyaLAN

/// What one lamp shows, apart from its brightness: one color, or two or three that blend into each other.
struct Look: Codable, Equatable, Sendable {
    enum Kind: String, CaseIterable { case solid, gradient, moving }

    static let maximumTints = 3
    static let usualSpeed = 50

    /// From the top of the lamp to the bottom. Never empty.
    var tints: [Preset.Tint]
    /// 1 (slow)...100 (fast) if the colors flow along the lamp.
    var speed: Int?

    var kind: Kind { tints.count < 2 ? .solid : speed == nil ? .gradient : .moving }

    init(_ tints: [Preset.Tint], speed: Int? = nil) {
        self.tints = tints
        self.speed = speed
    }

    init(_ state: LampState) {
        if let gradient = state.gradient {
            self.init(gradient.colors.map { Preset.Tint($0) }, speed: gradient.speed)
        } else {
            self.init([Preset.Tint(state.shownColor)])
        }
    }

    /// Nil if this is a single color.
    func gradient(brightness: Int) -> LampGradient? {
        LampGradient(colors: tints.map { $0.color(brightness: brightness) }, brightness: brightness, speed: speed)
    }

    /// The colors as they pass by when they flow.
    var loop: [Preset.Tint] {
        kind == .solid ? tints : LampGradient.loop(tints.map { $0.color(brightness: 0) }).map { Preset.Tint($0) }
    }

    /// Whether both look the same. It doesn't matter which end is up, as swapping the colors keeps a preset,
    /// nor how fast they move.
    func isLike(_ other: Look) -> Bool {
        guard kind == other.kind else { return false }
        let own = tints.map(\.normalized), others = other.tints.map(\.normalized)
        return own == others || own == others.reversed()
    }
}

extension Preset.Tint {
    func color(brightness: Int) -> LampColor { LampColor(hue: hue, saturation: saturation, value: brightness) }

    /// White has no hue, and 360° is 0°.
    var normalized: Self { Self(hue: saturation == 0 ? 0 : hue % 360, saturation: saturation) }

    func blended(with other: Self, part: Double) -> Self {
        Self(color(brightness: 0).blended(with: other.color(brightness: 0), part: part))
    }
}
