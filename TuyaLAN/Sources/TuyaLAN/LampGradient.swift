import Foundation

/// Two or three colors that blend into each other along the lamp, still or flowing.
///
/// The lamp blends and moves the colors itself, so one command is enough. It never reports a still
/// gradient in its state: whoever sent it has to remember it.
public struct LampGradient: Codable, Equatable, Hashable, Sendable {
    /// From the top of the lamp to the bottom. All have the same `value`, the gradient's brightness.
    public let colors: [LampColor]
    /// 1 (slow)...100 (fast), or nil if the gradient stands still.
    public let speed: Int?

    /// Nil unless there are 2 or 3 colors.
    public init?(colors: [LampColor], brightness: Int, speed: Int? = nil) {
        guard (2...3).contains(colors.count) else { return nil }
        self.colors = colors.map { $0.with(value: brightness) }
        self.speed = speed.map { min(max($0, 1), 100) }
    }

    /// 0...1000.
    public var brightness: Int { colors.first?.value ?? 0 }

    public func with(brightness: Int) -> LampGradient {
        LampGradient(colors: colors, brightness: brightness, speed: speed) ?? self
    }

    /// The mode the lamp is in while it shows this.
    public var mode: LampMode { speed == nil ? .color : .scene }

    /// The mode and the gradient, for one command.
    var points: DataPoints {
        [DP.mode: .string(mode.rawValue), speed == nil ? DP.segments : DP.scene: .string(bytes.base64EncodedString())]
    }

    private var bytes: Data {
        guard let speed else {
            // Version, combination of colors, blending, 20 segments, uniform width. The lamp counts from the bottom.
            return colors.reversed().reduce(into: Data([0, 3, 1, 20, 0])) {
                $0 += Self.word($1.hue) + Self.word($1.saturation) + Self.word($1.value)
            }
        }
        // Version, scene number, flowing, interval and duration of a change, three bytes of options, brightness.
        let header: [UInt8] = [1, 0xC9, 0x0A, UInt8(speed), UInt8(speed), 0, 0, 0, UInt8(max(brightness / 10, 1))]
        return Self.loop(colors).reduce(into: Data(header)) {
            $0 += Self.word($1.hue) + [UInt8($1.saturation / 10)]
        }
    }

    /// The colors there and back, with a color between each two, so that a repeating flow has no hard edge.
    public static func loop(_ colors: [LampColor]) -> [LampColor] {
        let round = colors + colors.dropFirst().dropLast().reversed()
        return round.indices.flatMap { [round[$0], round[$0].blended(with: round[($0 + 1) % round.count], part: 0.5)] }
    }

    private static func word(_ number: Int) -> [UInt8] { [UInt8(number >> 8), UInt8(number & 0xFF)] }
}

extension LampColor {
    /// The color at `part` (0...1) of the way to `other`, the shorter way around the color wheel.
    public func blended(with other: LampColor, part: Double) -> LampColor {
        func between(_ first: Int, _ second: Int) -> Int { first + Int((Double(second - first) * part).rounded(.down)) }
        // White has no hue of its own.
        let start = saturation == 0 ? other.hue : hue, end = other.saturation == 0 ? start : other.hue
        let way = ((end - start) % 360 + 540) % 360 - 180
        return LampColor(
            hue: (between(start, start + way) + 360) % 360, saturation: between(saturation, other.saturation),
            value: between(value, other.value))
    }
}
