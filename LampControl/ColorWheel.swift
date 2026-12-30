import SwiftUI
import TuyaLAN

/// Hue around the circle, saturation from the white center outwards.
struct ColorWheel: View {
    let color: LampColor
    let onChange: (_ hue: Int, _ saturation: Int) -> Void

    private static let hues = stride(from: 0.0, through: 1.0, by: 1.0 / 12).map {
        Color(hue: $0, saturation: 1, brightness: 1)
    }
    private static let thumbSize: CGFloat = 34

    var body: some View {
        GeometryReader { proxy in
            let radius = proxy.size.width / 2
            Circle()
                .fill(AngularGradient(colors: Self.hues, center: .center))
                .overlay {
                    Circle().fill(RadialGradient(
                        colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
                }
                .overlay {
                    Circle()
                        .fill(Color(color))
                        .stroke(.white, lineWidth: 3)
                        .shadow(radius: 3)
                        .frame(width: Self.thumbSize, height: Self.thumbSize)
                        .offset(thumbOffset(radius: radius))
                }
                .contentShape(.circle)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let (hue, saturation) = Self.selection(at: drag.location, radius: radius)
                    onChange(hue, saturation)
                })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityRepresentation {
            VStack {
                Slider(value: binding(\.hue) { ($0, color.saturation) }, in: 0...360, step: 10) { Text("Hue") }
                Slider(value: binding(\.saturation) { (color.hue, $0) }, in: 0...1000, step: 50) { Text("Saturation") }
            }
        }
    }

    /// Positions outside the wheel count as its edge.
    static func selection(at point: CGPoint, radius: CGFloat) -> (hue: Int, saturation: Int) {
        let x = point.x - radius, y = point.y - radius
        let degrees = atan2(y, x) * 180 / .pi
        let hue = Int((degrees < 0 ? degrees + 360 : degrees).rounded())
        return (hue, Int((min(hypot(x, y) / radius, 1) * 1000).rounded()))
    }

    private func thumbOffset(radius: CGFloat) -> CGSize {
        let angle = CGFloat(color.hue) * .pi / 180
        let distance = radius * CGFloat(color.saturation) / 1000
        return CGSize(width: cos(angle) * distance, height: sin(angle) * distance)
    }

    private func binding(
        _ value: KeyPath<LampColor, Int>, _ selection: @escaping (Int) -> (Int, Int)
    ) -> Binding<Double> {
        Binding(get: { Double(color[keyPath: value]) }, set: { newValue in
            let (hue, saturation) = selection(Int(newValue))
            onChange(hue, saturation)
        })
    }
}

extension Color {
    /// The lamp's hue and saturation at full brightness, as the light itself would look.
    init(_ color: LampColor) {
        self.init(hue: Double(color.hue) / 360, saturation: Double(color.saturation) / 1000, brightness: 1)
    }
}
