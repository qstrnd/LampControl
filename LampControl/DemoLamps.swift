#if DEBUG
import TuyaLAN

/// Made-up lamps for working on the design without switching real ones: LAMP_DEMO=1.
extension LampHome {
    static func demo() -> LampHome {
        let lamps = [
            ("Lamp TV Left", "Living Room", "192.0.2.1", LampState(isOn: true, mode: .color, color: LampColor(hue: 25, saturation: 950, value: 600))),
            ("Lamp TV Right", "Living Room", "192.0.2.2", LampState(isOn: true, mode: .color, color: LampColor(hue: 330, saturation: 750, value: 600))),
            ("Lamp Left", "Bedroom", "192.0.2.3", LampState(isOn: false, mode: .color, color: LampColor(hue: 245, saturation: 800, value: 300))),
            ("Lamp Right", "Bedroom", "192.0.2.4", LampState(isOn: false, mode: .color, color: LampColor(hue: 180, saturation: 850, value: 300))),
        ]
        let states = Dictionary(uniqueKeysWithValues: lamps.map { ($0.2, $0.3) })
        let home = LampHome(store: LampStore(defaults: nil, keys: TemporaryKeys()), finder: NoFinder()) { host, _ in
            DemoLamp(state: states[host] ?? LampState(isOn: true, mode: .color, color: LampColor(hue: 25, saturation: 950, value: 600)))
        }
        for (name, room, host, _) in lamps {
            try? home.update(SavedLamp(name: name, room: room, host: host), newKey: "0123456789abcdeF")
        }
        return home
    }
}

private struct NoFinder: LampFinding {
    func candidates(excluding known: Set<String>) -> [String] { [] }
    func accepts(_ key: LocalKey, host: String) -> Bool { false }
}

private actor DemoLamp: LampControlling {
    private var state: LampState

    init(state: LampState) { self.state = state }

    func status() -> LampState { state }
    func setPower(_ isOn: Bool) -> LampState {
        state.isOn = isOn
        return state
    }
    func setColor(_ color: LampColor) -> LampState {
        state = LampState(isOn: true, mode: .color, color: color)
        return state
    }
    func setGradient(_ gradient: LampGradient) -> LampState {
        state = LampState(isOn: true, mode: gradient.mode, color: state.color, gradient: gradient)
        return state
    }
    func disconnect() {}
}
#endif
