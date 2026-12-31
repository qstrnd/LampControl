import Foundation

/// A color as the lamp stores it in DP 24. Out-of-range values are clamped.
public struct LampColor: Codable, Equatable, Hashable, Sendable {
    /// Degrees, 0...360.
    public let hue: Int
    /// 0...1000.
    public let saturation: Int
    /// Brightness, 0...1000.
    public let value: Int

    public init(hue: Int, saturation: Int, value: Int) {
        self.hue = min(max(hue, 0), 360)
        self.saturation = min(max(saturation, 0), 1000)
        self.value = min(max(value, 0), 1000)
    }

    /// Parses `HHHHSSSSVVVV`, three 16-bit hexadecimal numbers.
    init?(dataPoint: String) {
        let bytes = Array(dataPoint.utf8)
        guard bytes.count == 12, dataPoint.allSatisfy(\.isHexDigit) else { return nil }
        let parts = stride(from: 0, to: 12, by: 4).compactMap {
            UInt16(String(decoding: bytes[$0..<$0 + 4], as: UTF8.self), radix: 16).map(Int.init)
        }
        guard parts.count == 3 else { return nil }
        self.init(hue: parts[0], saturation: parts[1], value: parts[2])
    }

    var dataPoint: String {
        String(format: "%04x%04x%04x", hue, saturation, value)
    }

    public func with(value: Int) -> LampColor {
        LampColor(hue: hue, saturation: saturation, value: value)
    }
}

public enum LampMode: String, Codable, Sendable {
    case white
    case color = "colour"
    case scene
    case music
}

public struct LampState: Codable, Equatable, Sendable {
    public var isOn: Bool
    public var mode: LampMode
    /// The single color the lamp has stored. A gradient doesn't change it.
    public var color: LampColor
    /// What is shown instead of `color`. The lamp doesn't report it, so it is nil in a state read from the lamp.
    public var gradient: LampGradient?

    /// The lamp has no separate brightness data point: this is the V part of its colors, 0...1000.
    public var brightness: Int { gradient?.brightness ?? color.value }

    public init(isOn: Bool, mode: LampMode, color: LampColor, gradient: LampGradient? = nil) {
        self.isOn = isOn
        self.mode = mode
        self.color = color
        self.gradient = gradient
    }

    /// This state, just read from the lamp, together with the gradient of an earlier one if the lamp still seems
    /// to show it: a color chosen in another app changes the stored color, a scene or white light the mode.
    public func keepingGradient(of earlier: LampState?) -> LampState {
        guard gradient == nil, let earlier, let gradient = earlier.gradient,
              mode == gradient.mode, color == earlier.color else { return self }
        return LampState(isOn: isOn, mode: mode, color: color, gradient: gradient)
    }

    /// The color to send to change only the brightness (`LampClient.minimumBrightness`...1000).
    ///
    /// Brightness exists only as part of the color, so sending it switches the lamp to color mode.
    /// Coming from white mode, saturation becomes 0 so that the light stays white.
    public func color(withBrightness brightness: Int) -> LampColor {
        LampColor(
            hue: color.hue,
            saturation: mode == .white ? 0 : color.saturation,
            value: max(brightness, LampClient.minimumBrightness)
        )
    }

    init?(_ points: DataPoints) {
        guard case .bool(let isOn) = points[DP.power],
              case .string(let rawMode) = points[DP.mode], let mode = LampMode(rawValue: rawMode),
              case .string(let rawColor) = points[DP.color], let color = LampColor(dataPoint: rawColor) else {
            return nil
        }
        self.isOn = isOn
        self.mode = mode
        self.color = color
    }
}

/// Data points confirmed on the real lamp; see docs/lamp-data-points.md.
enum DP {
    static let power = "20"
    static let mode = "21"
    static let color = "24"
    /// Moving gradients.
    static let scene = "51"
    /// Colors along the lamp. Holds the last change to them, also after another color was set.
    static let segments = "61"
}
