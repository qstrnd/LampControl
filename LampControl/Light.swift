import SwiftUI
import TuyaLAN

/// What a lamp gives off. The app's look is built from this: the lamps light up the screen, and glass
/// controls on top pick up their colors.
struct Light: Equatable {
    var tint: Preset.Tint
    var isOn: Bool
    /// 0...1000.
    var brightness: Int

    init(_ state: LampState) {
        tint = Preset.Tint(state.shownColor)
        isOn = state.isOn
        brightness = state.brightness
    }

    var color: Color { Color(tint) }
    /// How strongly it shows. Even a dimmed lamp stays visible.
    var strength: Double { isOn ? 0.35 + 0.65 * Double(brightness) / 1000 : 0 }
}

/// The page background, lit by the lamps.
struct LitBackground: View {
    let lights: [Light]
    @Environment(\.colorScheme) private var colorScheme

    /// Where the lights shine from, in parts of the screen.
    private static let sources = [
        UnitPoint(x: 0.05, y: 0.12), UnitPoint(x: 0.95, y: 0.3), UnitPoint(x: 0.1, y: 0.62), UnitPoint(x: 0.9, y: 0.88),
    ]

    var body: some View {
        GeometryReader { proxy in
            let radius = max(proxy.size.width, proxy.size.height) * 0.55
            ZStack {
                colorScheme == .dark ? Color.black : Color(.systemGroupedBackground)
                ForEach(lights.indices, id: \.self) { index in
                    let source = Self.sources[index % Self.sources.count]
                    Circle()
                        .fill(RadialGradient(
                            colors: [lights[index].color, lights[index].color.opacity(0)],
                            center: .center, startRadius: 0, endRadius: radius))
                        .frame(width: radius * 2, height: radius * 2)
                        .position(x: proxy.size.width * source.x, y: proxy.size.height * source.y)
                        .opacity(lights[index].strength * glow(of: lights[index]))
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: lights)
        .accessibilityHidden(true)
    }

    /// In dark mode, pale light is held back so that white text stays readable on it.
    private func glow(of light: Light) -> Double {
        colorScheme == .dark ? 0.25 + 0.3 * Double(light.tint.saturation) / 1000 : 0.5
    }
}

/// Rings of light around a round control. They reach further the brighter the lamps are.
struct LightRings: View {
    let lights: [Light]
    /// Diameter of the control.
    let size: CGFloat
    /// How far the outermost ring reaches beyond the control at full brightness.
    let reach: CGFloat

    var body: some View {
        let strength = lights.map(\.strength).max() ?? 0
        ZStack {
            ForEach(1..<4) { ring in
                Circle()
                    .fill(lights.fill)
                    .frame(width: size, height: size)
                    .scaleEffect(1 + 2 * reach * strength * CGFloat(ring) / 3 / size)
                    .opacity(strength > 0 ? 0.17 : 0)
            }
        }
        .animation(.spring(duration: 0.5), value: lights)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Switches one or more lamps on and off.
struct PowerOrb: View {
    let name: String
    let lights: [Light]
    var size: CGFloat = 64
    /// Turns this on and everything else off. If set, it is offered when the button is held.
    var turnOnOnly: (() -> Void)?
    let setPower: (Bool) -> Void

    private var isOn: Bool { lights.contains(where: \.isOn) }
    private var onlyTitle: String { isOn ? "Turn Others Off" : "Turn On, Others Off" }

    var body: some View {
        Group {
            if let turnOnOnly {
                // Holding opens the menu; the finger can slide to an option without lifting.
                Menu {
                    Button(isOn ? "Turn Off" : "Turn On", systemImage: "power") { setPower(!isOn) }
                    Button(onlyTitle, systemImage: "scope", action: turnOnOnly)
                } label: {
                    face
                } primaryAction: {
                    setPower(!isOn)
                }
                .menuOrder(.fixed)
                .accessibilityAction(named: onlyTitle, turnOnOnly)
            } else {
                Button { setPower(!isOn) } label: { face }
            }
        }
        .buttonStyle(PressedScale())
        .animation(.easeInOut(duration: 0.25), value: lights)
        .sensoryFeedback(.impact, trigger: isOn)
        .accessibilityLabel("\(name), power")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    private var face: some View {
        Image(systemName: "power")
            .font(.system(size: size * 0.32, weight: .semibold))
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(width: size, height: size)
            .background { Circle().fill(.blue).opacity(isOn ? 1 : 0) }
            .background(Color(.tertiarySystemBackground), in: .circle)
            .overlay { Circle().strokeBorder(.white.opacity(isOn ? 0 : 0.15)) }
            .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
            .contentShape(.circle)
    }
}

/// Brightness as a bar that fills with the lamps' light.
///
/// Dragging is relative, so touching the bar while scrolling past it changes nothing.
struct BrightnessBar: View {
    let brightness: Int
    let lights: [Light]
    /// On the page itself the bar is glass; on a glass card it must not be.
    var isGlass = false
    let onChange: (Int) -> Void

    @State private var start: Int?
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 46
    private static let range = LampClient.minimumBrightness...1000

    var body: some View {
        let isOn = lights.contains(where: \.isOn)
        GeometryReader { proxy in
            let filled = proxy.size.width * CGFloat(brightness) / 1000
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(lights.slantedFill(in: CGSize(width: filled, height: proxy.size.height)))
                    .opacity(isOn ? 0.9 : 0.25)
                    .frame(width: filled)
                label.foregroundStyle(.primary.opacity(0.75))
                    .mask(alignment: .trailing) { Rectangle().frame(width: isOn ? proxy.size.width - filled : nil) }
                if isOn {
                    // Dark on the light, whatever the appearance.
                    label.foregroundStyle(.black.opacity(0.7))
                        .mask(alignment: .leading) { Rectangle().frame(width: filled) }
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(.capsule)
            .gesture(HorizontalPan { phase, distance in
                if phase == .began { start = brightness }
                guard let start else { return }
                onChange(Self.brightness(from: start, dragged: distance / proxy.size.width))
                if phase == .ended || phase == .cancelled { self.start = nil }
            })
        }
        .clipShape(.capsule)
        .frame(height: height)
        .modifier(BarSurface(isGlass: isGlass))
        .accessibilityRepresentation {
            Slider(
                value: Binding(get: { (Double(brightness) / 10).rounded() }, set: { onChange(Int(($0 * 10).rounded())) }),
                in: Double(Self.range.lowerBound) / 10...100, step: 5
            ) {
                Text("Brightness in percent")
            }
        }
    }

    private var label: some View {
        HStack {
            Image(systemName: "sun.max.fill")
            Spacer()
            Text(brightness.asPercent).monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 16)
    }

    /// `part` is the dragged distance as a part of the bar's width.
    static func brightness(from start: Int, dragged part: CGFloat) -> Int {
        min(max(start + Int((part * 1000).rounded()), range.lowerBound), range.upperBound)
    }

    private struct BarSurface: ViewModifier {
        let isGlass: Bool

        func body(content: Content) -> some View {
            if isGlass {
                content.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content.background(.primary.opacity(0.08), in: .capsule)
            }
        }
    }
}

/// Recognizes only sideways drags, so that a page can still be scrolled from the same place.
/// SwiftUI's own `DragGesture` would block the scrolling.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let onChange: (UIGestureRecognizer.State, _ distance: CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        onChange(recognizer.state, recognizer.translation(in: recognizer.view).x)
    }
}

/// A preset as a round swatch with its name below, and a ring while its colors are shown.
struct PresetBubble: View {
    let preset: Preset
    let room: LampRoom
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 72

    var body: some View {
        let isShown = room.isShowing(preset)
        Button { room.apply(preset) } label: {
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    ForEach(preset.tints.indices, id: \.self) { Color(preset.tints[$0]) }
                }
                .clipShape(.circle)
                .overlay { Circle().strokeBorder(.primary.opacity(0.12)) }
                .frame(width: 48, height: 48)
                .padding(5)
                .overlay { Circle().strokeBorder(.primary, lineWidth: 2.5).opacity(isShown ? 1 : 0) }
                Text(preset.name)
                    .font(.caption)
                    .fontWeight(isShown ? .semibold : .regular)
                    .lineLimit(1)
                    .frame(width: width)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressedScale())
        .animation(.easeInOut(duration: 0.25), value: isShown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(isShown ? [.isButton, .isSelected] : .isButton)
    }
}

struct PressedScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// Used instead of the system's `.glass` style, whose buttons take touches meant for a menu above them.
struct GlassCapsule: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .contentShape(.capsule)
            .glassEffect(in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

private extension [Light] {
    /// The lamps' colors side by side, softly blending into each other.
    var fill: some ShapeStyle { fill(from: .leading, to: .trailing) }

    /// The same at a slant, for an area of this size.
    func slantedFill(in size: CGSize) -> some ShapeStyle {
        let angle = Angle.degrees(35).radians
        let width = Swift.max(size.width, 1), height = Swift.max(size.height, 1)
        // Just long enough for the outer colors to reach the corners.
        let length = width * cos(angle) + height * sin(angle)
        let x = length * cos(angle) / width / 2, y = length * sin(angle) / height / 2
        return fill(from: UnitPoint(x: 0.5 - x, y: 0.5 - y), to: UnitPoint(x: 0.5 + x, y: 0.5 + y))
    }

    private func fill(from start: UnitPoint, to end: UnitPoint) -> some ShapeStyle {
        // The perceptual color space keeps the blend from turning gray.
        .linearGradient(Gradient(colors: map(\.color)).colorSpace(.perceptual), startPoint: start, endPoint: end)
    }
}

extension View {
    func glassCard() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(in: .rect(cornerRadius: 32))
    }
}
