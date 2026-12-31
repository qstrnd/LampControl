import SwiftUI
import TuyaLAN

/// Shows a room's lamps with their light, and changes it: single colors, or gradients that stand still or move.
///
/// Choosing a color opens the wheel between the lamps, which stay visible as a preview.
struct LightEditor: View {
    let room: LampRoom
    /// The color being chosen: for single colors the lamp's index, otherwise the color's place in the gradient.
    @State private var chosen: Int?
    /// The lamp whose gradient is edited while the lamps are separate.
    @State private var selectedLamp = 0
    /// Set by the user to give lamps that still look the same different gradients.
    @State private var isSplit = false

    var body: some View {
        let looks = room.looks
        VStack(spacing: 20) {
            stage(looks)
            KindPicker(kind: room.kind) { kind in
                withAnimation(Self.motion) {
                    chosen = nil
                    room.setKind(kind)
                }
            }
            colorButtons
            if let speed = looks.compactMap(\.speed).first {
                SpeedBar(speed: speed, onChange: room.setSpeed)
            }
        }
        .onChange(of: looks.map(\.tints)) {
            // A preset or random colors can give all lamps the same again, or a gradient fewer colors.
            if room.isUniform { isSplit = false }
            if let chosen, chosen >= tints.count { self.chosen = nil }
        }
        .onChange(of: looks.count) { selectedLamp = 0 }
        .onChange(of: room.kind) { chosen = nil }
    }

    private static let motion = Animation.smooth(duration: 0.45)

    // MARK: - What is edited

    private var isSolid: Bool { room.kind == .solid }
    /// Whether each lamp has its own gradient.
    private var isSeparate: Bool { !isSolid && room.looks.count > 1 && (isSplit || !room.isUniform) }
    private var lamp: Int { isSeparate && room.looks.indices.contains(selectedLamp) ? selectedLamp : 0 }
    private var editedLamps: [Int] { isSeparate ? [lamp] : Array(room.looks.indices) }

    private var tints: [Preset.Tint] {
        let looks = room.looks
        if isSolid { return looks.map { $0.tints[0] } }
        return looks.indices.contains(lamp) ? looks[lamp].tints : []
    }

    private var lampNames: [String] { LampRoom.shortNames(room.reachable.map(\.lamp.name)) }

    private var tintNames: [String] {
        if isSolid { return lampNames.count == 1 ? ["Color"] : lampNames }
        return tints.indices.map { $0 == 0 ? "Top" : $0 == tints.count - 1 ? "Bottom" : "Middle" }
    }

    private var tintInitials: [String] {
        if isSolid { return lampNames.count == 1 ? [""] : LampRoom.initials(room.reachable.map(\.lamp.name)) }
        return tintNames.map { String($0.prefix(1)) }
    }

    private func setTint(_ tint: Preset.Tint, at index: Int) {
        if isSolid { room.setTint(tint, at: [index]) } else { room.setTint(tint, point: index, at: editedLamps) }
    }

    private func choose(_ index: Int?, of lamp: Int? = nil) {
        withAnimation(Self.motion) {
            if let lamp { selectedLamp = lamp }
            chosen = index
        }
    }

    // MARK: - Lamps and wheel

    private func stage(_ looks: [Look]) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                ForEach(looks.indices, id: \.self) { index in
                    let place = LampPlace(index: index, count: looks.count, width: size.width, isAside: chosen != nil)
                    lamp(looks[index], at: index, place: place)
                        .position(x: place.x, y: size.height / 2)
                }
                if chosen == nil, looks.count > 1, !isSolid { linkButton.position(x: size.width / 2, y: 145) }
                if chosen != nil {
                    wheel
                        .frame(width: min(258, size.width - 2 * LampPlace.side - 8))
                        .position(x: size.width / 2, y: 145)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
        }
        .frame(height: 330)
        .opacity(room.isOn ? 1 : 0.35)
    }

    private var wheel: some View {
        let tints = tints, names = tintNames, initials = tintInitials
        return ColorWheel(handles: tints.indices.map { .init(tint: tints[$0], name: names[$0], initial: initials[$0]) }) {
            chosen = $0
            setTint($1, at: $0)
        }
        .overlay { if !isSolid { WheelLine(tints: tints).allowsHitTesting(false).accessibilityHidden(true) } }
    }

    private func lamp(_ look: Look, at index: Int, place: LampPlace) -> some View {
        let isSelected = isSeparate && lamp == index
        return VStack(spacing: 10) {
            ZStack {
                LampPreview(look: look, strength: room.lights[index].strength, place: place)
                // On a moving gradient the colors have no fixed place.
                if chosen == nil, look.kind != .moving {
                    VStack {
                        ForEach(look.tints.indices, id: \.self) { point in
                            if point > 0 { Spacer() }
                            ColorPoint(tint: look.tints[point]) { choose(isSolid ? index : point, of: index) }
                        }
                    }
                    .frame(height: LampPlace.height + 10)
                    .transition(.opacity)
                    .accessibilityHidden(true)  // the buttons below do the same
                }
            }
            .frame(height: LampPlace.height + 10)
            Button { withAnimation(.snappy) { selectedLamp = index } } label: {
                Text(lampNames[index])
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(isSelected ? Color(.systemBackground) : Color(.label))
                    .padding(.horizontal, isSeparate ? 10 : 0)
                    .padding(.vertical, 5)
                    .background { if isSelected { Capsule().fill(Color(.label)) } }
                    .frame(maxWidth: place.nameWidth)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(isSeparate)
            .accessibilityHidden(!isSeparate)
            .accessibilityLabel("Edit \(lampNames[index])")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .frame(height: 330, alignment: .top)
    }

    private var linkButton: some View {
        Button {
            withAnimation(Self.motion) {
                if isSeparate {
                    isSplit = false
                    room.unify()
                } else {
                    selectedLamp = 0
                    isSplit = true
                }
            }
        } label: {
            RoundIcon(name: isSeparate ? "personalhotspot.slash" : "link").contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Same Gradient on All Lamps")
        .accessibilityAddTraits(isSeparate ? [] : .isSelected)
    }

    // MARK: - Colors

    private var colorButtons: some View {
        // Without the names if there is no room for them.
        ViewThatFits(in: .horizontal) {
            colorButtons(named: true)
            colorButtons(named: false)
        }
    }

    private func colorButtons(named: Bool) -> some View {
        let tints = tints, names = tintNames
        return HStack(spacing: 12) {
            ForEach(tints.indices, id: \.self) { index in
                Button { choose(chosen == index ? nil : index) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(Color(tints[index])).frame(width: 26, height: 26)
                        if named { Text(names[index]).font(.subheadline.weight(.semibold)).lineLimit(1) }
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, named ? 16 : 10)
                    .frame(height: 46)
                    .contentShape(.capsule)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .overlay { if chosen == index { Capsule().strokeBorder(.primary, lineWidth: 2.5) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose \(names[index])")
                .accessibilityAddTraits(chosen == index ? .isSelected : [])
            }
            if !isSolid { countButton }
            if chosen != nil {
                Button { choose(nil) } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(.blue, in: .circle)
                }
                .buttonStyle(PressedScale())
                .accessibilityLabel("Done")
            } else if tints.count > 1 {
                Button { withAnimation(Self.motion) { room.swapColors(at: editedLamps) } } label: {
                    RoundIcon(name: isSolid ? "arrow.left.arrow.right" : "arrow.up.arrow.down")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Swap Colors")
            }
        }
        .fixedSize()
    }

    /// Adds a color, or removes the one being chosen from a gradient that can't have more.
    @ViewBuilder private var countButton: some View {
        if tints.count < Look.maximumTints {
            Button {
                room.addTint(at: editedLamps)
                choose(tints.count - 2)
            } label: {
                RoundIcon(name: "plus")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add Color")
        } else if let chosen {
            Button {
                choose(nil)
                withAnimation(Self.motion) { room.removeTint(chosen, at: editedLamps) }
            } label: {
                RoundIcon(name: "minus")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove Color")
        }
    }
}

/// Where a lamp stands: spread over the width, or at the sides to make room for the wheel.
private struct LampPlace {
    static let height: CGFloat = 280
    /// Width of the space for lamps on each side of the wheel.
    static let side: CGFloat = 52

    let x: CGFloat
    let nameWidth: CGFloat
    let tube: CGFloat
    let glow: CGFloat
    let blur: CGFloat

    init(index: Int, count: Int, width: CGFloat, isAside: Bool) {
        if isAside {
            let left = (count + 1) / 2, isLeft = index < left
            let part = Self.side / CGFloat(isLeft ? left : count - left)
            x = (isLeft ? 0 : width - Self.side) + part * (CGFloat(isLeft ? index : index - left) + 0.5)
            nameWidth = part
            tube = min(22, part - 6)
        } else {
            nameWidth = width / CGFloat(count)
            x = nameWidth * (CGFloat(index) + 0.5)
            tube = 30
        }
        glow = tube * (isAside ? 1.8 : 2.5)
        blur = isAside ? 22 : 38
    }
}

/// A lamp as a glowing tube.
private struct LampPreview: View {
    let look: Look
    let strength: Double
    let place: LampPlace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: look.kind != .moving || reduceMotion)) { context in
            let fill = look.fill(at: context.date.timeIntervalSinceReferenceDate)
            ZStack {
                Capsule().fill(fill)
                    .frame(width: place.glow, height: LampPlace.height)
                    .blur(radius: place.blur)
                    .opacity(0.9 * strength)
                Capsule().fill(fill)
                    .frame(width: place.tube, height: LampPlace.height)
                    .overlay { Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 2) }
            }
        }
        .accessibilityHidden(true)
    }
}

extension Look {
    /// From top to bottom. Moving colors are shown as they are at this time, in seconds.
    func fill(at time: TimeInterval = 0) -> LinearGradient {
        LinearGradient(colors: shown(at: time).map { Color($0) }, startPoint: .top, endPoint: .bottom)
    }

    private func shown(at time: TimeInterval) -> [Preset.Tint] {
        guard let speed, kind == .moving else {
            // In between as the lamp blends them: around the color wheel.
            return zip(tints, tints.dropFirst()).flatMap { first, second in
                (0..<4).map { first.blended(with: second, part: Double($0) / 4) }
            } + tints.suffix(1)
        }
        let loop = loop, count = Double(loop.count)
        let start = (time * Double(speed) / 250).truncatingRemainder(dividingBy: 1) * count
        return (0...12).map { step in
            let place = (start + Double(step) / 12 * count * 0.75).truncatingRemainder(dividingBy: count)
            let index = Int(place)
            return loop[index].blended(with: loop[(index + 1) % loop.count], part: place - Double(index))
        }
    }
}

/// A color on a lamp that can be tapped.
private struct ColorPoint: View {
    let tint: Preset.Tint
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(tint))
                .frame(width: 32, height: 32)
                .padding(5)
                .glassEffect(in: .circle)
                .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                .contentShape(.circle.inset(by: -8))
        }
        .buttonStyle(.plain)
    }
}

private struct RoundIcon: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: 46, height: 46)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
    }
}

/// Joins the wheel's handles in the order of the gradient.
private struct WheelLine: View {
    let tints: [Preset.Tint]

    var body: some View {
        GeometryReader { proxy in
            let radius = proxy.size.width / 2
            let points = tints.map { tint in
                let offset = ColorWheel.offset(of: tint, radius: radius)
                return CGPoint(x: radius + offset.width, y: radius + offset.height)
            }
            Path { path in
                for (start, end) in zip(points, points.dropFirst()) {
                    let distance = hypot(end.x - start.x, end.y - start.y)
                    guard distance > 50 else { continue }  // the handles touch
                    let gap = 25 / distance
                    func place(_ part: CGFloat) -> CGPoint {
                        CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
                    }
                    path.move(to: place(gap))
                    path.addLine(to: place(1 - gap))
                }
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .shadow(color: .black.opacity(0.3), radius: 3)
        }
    }
}

private struct KindPicker: View {
    let kind: Look.Kind
    let onChange: (Look.Kind) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Look.Kind.allCases, id: \.self) { item in
                Button { onChange(item) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.icon)
                        Text(item.rawValue.capitalized).lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(item == kind ? Color(.systemBackground) : Color(.label))
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background { if item == kind { Capsule().fill(Color(.label)) } }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == kind ? .isSelected : [])
            }
        }
        .padding(4)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)  // larger labels would not fit
        .glassEffect(in: .capsule)
    }
}

private extension Look.Kind {
    var icon: String {
        switch self {
        case .solid: "circle.fill"
        case .gradient: "circle.lefthalf.filled"
        case .moving: "wind"
        }
    }
}

private struct SpeedBar: View {
    let speed: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
            Slider(value: Binding(get: { Double(speed) }, set: { onChange(Int($0)) }), in: 1...100) { Text("Speed") }
                .tint(Color(.label).opacity(0.55))
            Image(systemName: "hare.fill").foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .glassEffect(in: .capsule)
    }
}
