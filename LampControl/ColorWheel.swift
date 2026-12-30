import SwiftUI
import TuyaLAN

/// Hue around the circle, saturation from the white center outwards. One handle for each lamp.
struct ColorWheel: View {
    struct Handle: Equatable {
        var tint: Preset.Tint
        /// For VoiceOver.
        var name: String
        var initial = ""
    }

    let handles: [Handle]
    let onChange: (_ index: Int, Preset.Tint) -> Void
    /// The handle being dragged.
    @State private var dragged: Int?

    private static let hues = stride(from: 0.0, through: 1.0, by: 1.0 / 12).map {
        Color(hue: $0, saturation: 1, brightness: 1)
    }
    private static let thumbSize: CGFloat = 46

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
                    ForEach(handles.indices, id: \.self) { index in
                        thumb(handles[index]).offset(Self.offset(of: handles[index].tint, radius: radius))
                    }
                }
                .contentShape(.circle)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let index = dragged ?? Self.nearest(to: drag.startLocation, of: handles.map(\.tint), radius: radius)
                        guard let index, handles.indices.contains(index) else { return }
                        dragged = index
                        onChange(index, Self.selection(at: drag.location, radius: radius))
                    }
                    .onEnded { _ in dragged = nil })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityRepresentation {
            VStack {
                ForEach(handles.indices, id: \.self) { index in
                    Slider(value: binding(index, \.hue), in: 0...360, step: 10) {
                        Text("\(handles[index].name), hue")
                    }
                    Slider(value: binding(index, \.saturation), in: 0...1000, step: 50) {
                        Text("\(handles[index].name), saturation")
                    }
                }
            }
        }
    }

    private func thumb(_ handle: Handle) -> some View {
        Text(handle.initial)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.black.opacity(0.75))
            .frame(width: Self.thumbSize - 10, height: Self.thumbSize - 10)
            .background(Color(handle.tint), in: .circle)
            .padding(5)
            .glassEffect(.regular, in: .circle)
            .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
    }

    /// The handle to drag from `point`; of two at the same place, the one on top.
    static func nearest(to point: CGPoint, of tints: [Preset.Tint], radius: CGFloat) -> Int? {
        let distances = tints.map { tint in
            let offset = offset(of: tint, radius: radius)
            return hypot(point.x - radius - offset.width, point.y - radius - offset.height)
        }
        return distances.indices.reversed().min { distances[$0] < distances[$1] }
    }

    /// Positions outside the wheel count as its edge.
    static func selection(at point: CGPoint, radius: CGFloat) -> Preset.Tint {
        let x = point.x - radius, y = point.y - radius
        let degrees = atan2(y, x) * 180 / .pi
        let hue = Int((degrees < 0 ? degrees + 360 : degrees).rounded())
        return Preset.Tint(hue: hue, saturation: Int((min(hypot(x, y) / radius, 1) * 1000).rounded()))
    }

    private static func offset(of tint: Preset.Tint, radius: CGFloat) -> CGSize {
        let angle = CGFloat(tint.hue) * .pi / 180
        let distance = radius * CGFloat(tint.saturation) / 1000
        return CGSize(width: cos(angle) * distance, height: sin(angle) * distance)
    }

    private func binding(_ index: Int, _ part: WritableKeyPath<Preset.Tint, Int>) -> Binding<Double> {
        Binding(get: { Double(handles[index].tint[keyPath: part]) }, set: { newValue in
            var tint = handles[index].tint
            tint[keyPath: part] = Int(newValue)
            onChange(index, tint)
        })
    }
}

extension Color {
    /// Full brightness, as the light itself would look.
    init(_ tint: Preset.Tint) {
        self.init(hue: Double(tint.hue) / 360, saturation: Double(tint.saturation) / 1000, brightness: 1)
    }

    init(_ color: LampColor) { self.init(Preset.Tint(color)) }
}
