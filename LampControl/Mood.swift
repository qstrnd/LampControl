/// A direction for random colors.
enum Mood: String, CaseIterable, Identifiable {
    case anything, relaxing, energizing, romantic, dreamy, fresh

    var id: Self { self }
    var name: String { rawValue.capitalized }

    /// Stands for the mood in its picture.
    var sample: [Preset.Tint] {
        switch self {
        case .anything:
            [Preset.Tint(hue: 0, saturation: 800), Preset.Tint(hue: 60, saturation: 800), Preset.Tint(hue: 130, saturation: 700),
             Preset.Tint(hue: 210, saturation: 800), Preset.Tint(hue: 290, saturation: 700)]
        case .relaxing: [Preset.Tint(hue: 38, saturation: 600), Preset.Tint(hue: 14, saturation: 600)]
        case .energizing:
            [Preset.Tint(hue: 48, saturation: 1000), Preset.Tint(hue: 330, saturation: 950), Preset.Tint(hue: 200, saturation: 1000)]
        case .romantic: [Preset.Tint(hue: 350, saturation: 800), Preset.Tint(hue: 315, saturation: 650)]
        case .dreamy: [Preset.Tint(hue: 285, saturation: 600), Preset.Tint(hue: 225, saturation: 750)]
        case .fresh: [Preset.Tint(hue: 95, saturation: 650), Preset.Tint(hue: 175, saturation: 850)]
        }
    }

    /// A random color for every lamp. They go together but differ.
    func tints(count: Int) -> [Preset.Tint] {
        switch self {
        case .anything: Self.steps(of: [35, 60, 150].randomElement()!, count: count, saturation: 700...1000)
        case .relaxing: Self.spread(over: 5...48, count: count, saturation: 500...750)
        case .energizing: Self.steps(of: 140, count: count, saturation: 900...1000)
        case .romantic: Self.spread(over: 305...360, count: count, saturation: 550...850)
        case .dreamy: Self.spread(over: 215...300, count: count, saturation: 500...800)
        case .fresh: Self.spread(over: 85...195, count: count, saturation: 550...850)
        }
    }

    /// Hues with a fixed distance, starting anywhere on the color wheel.
    private static func steps(of step: Int, count: Int, saturation: ClosedRange<Int>) -> [Preset.Tint] {
        let start = Int.random(in: 0..<360)
        return (0..<count).map { Preset.Tint(hue: (start + $0 * step) % 360, saturation: .random(in: saturation)) }
    }

    /// One hue from the middle of each equal part of `hues`, so that no two are close, in random order.
    private static func spread(over hues: ClosedRange<Int>, count: Int, saturation: ClosedRange<Int>) -> [Preset.Tint] {
        let part = Double(hues.count - 1) / Double(max(count, 1))
        return (0..<count).map {
            let hue = Double(hues.lowerBound) + (Double($0) + .random(in: 0.25...0.75)) * part
            return Preset.Tint(hue: Int(hue), saturation: .random(in: saturation))
        }.shuffled()
    }
}
