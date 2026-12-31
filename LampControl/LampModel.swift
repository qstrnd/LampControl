import Observation
import TuyaLAN

/// The lamp operations the app uses. `LampClient` is the real one; tests use a fake.
protocol LampControlling: Sendable {
    func status() async throws -> LampState
    func setPower(_ isOn: Bool) async throws -> LampState
    func setColor(_ color: LampColor) async throws -> LampState
    func setGradient(_ gradient: LampGradient) async throws -> LampState
    func disconnect() async
}

extension LampClient: LampControlling {}

/// Holds what the screen shows and sends the user's changes to the lamp.
///
/// Changes appear immediately. While one is being sent, newer ones replace each other, so dragging
/// a control never builds up a queue and the last position always wins.
@MainActor
@Observable
final class LampModel {
    /// The state to show, including changes that are still on their way. Starts with the one from the
    /// last time the app ran, if there is one.
    private(set) var state: LampState?
    /// The last failure; cleared by the next success.
    private(set) var error: TuyaError?

    /// False until the lamp's address is known.
    var isConfigured: Bool { lamp != nil }
    /// Whether the last contact with the lamp worked. Assumed at first if its last state is known.
    var isReachable: Bool { isConfigured && state != nil && error == nil }

    private struct Change {
        var isOn: Bool?
        /// Only one of the two is set.
        var color: LampColor?
        var gradient: LampGradient?
    }

    private var lamp: (any LampControlling)?
    /// The last state the lamp itself reported; shown again when a change fails.
    @ObservationIgnored private(set) var confirmed: LampState?
    @ObservationIgnored private var pending: Change?
    @ObservationIgnored private var sending: Task<Void, Never>?
    /// Grows with every change, so that a status read before it can be recognized as outdated.
    @ObservationIgnored private var revision = 0

    init(lamp: (any LampControlling)? = nil, lastState: LampState? = nil) {
        self.lamp = lamp
        state = lastState
        confirmed = lastState
    }

    /// Uses another connection from now on, for example after the lamp's address changed.
    func connect(to lamp: any LampControlling) {
        let previous = self.lamp
        self.lamp = lamp
        error = nil
        revision += 1
        Task { await previous?.disconnect() }
    }

    // MARK: - Reading

    func refresh() async {
        guard let lamp, sending == nil else { return }
        let revision = revision
        do {
            let state = try await lamp.status()
            guard revision == self.revision else { return }
            accept(state)
        } catch {
            guard !Task.isCancelled, revision == self.revision else { return }
            self.error = error as? TuyaError ?? .connectionClosed
        }
    }

    /// Finishes sending and closes the connection, so that other apps can reach the lamp.
    func suspend() async {
        await finishSending()
        guard !Task.isCancelled else { return }
        await lamp?.disconnect()
    }

    func finishSending() async { await sending?.value }

    // MARK: - Changing

    func setPower(_ isOn: Bool) {
        guard state != nil else { return }
        state?.isOn = isOn
        enqueue { $0.isOn = isOn }
    }

    func setBrightness(_ brightness: Int) {
        guard let state else { return }
        if let gradient = state.gradient {
            setGradient(gradient.with(brightness: max(brightness, LampClient.minimumBrightness)))
        } else {
            setColor(state.color(withBrightness: brightness))
        }
    }

    /// Changes everything at once, and turns the lamp on.
    func show(_ look: Look, brightness: Int) {
        let brightness = max(brightness, LampClient.minimumBrightness)
        if let gradient = look.gradient(brightness: brightness) {
            setGradient(gradient)
        } else if let tint = look.tints.first {
            setColor(tint.color(brightness: brightness))
        }
    }

    /// Changes hue and saturation and keeps the brightness.
    func setHue(_ hue: Int, saturation: Int) {
        guard let state else { return }
        show(Look([Preset.Tint(hue: hue, saturation: saturation)]), brightness: state.brightness)
    }

    /// Also turns the lamp on, as it ignores colors while it is off.
    private func setColor(_ color: LampColor) {
        guard state != nil else { return }
        state = LampState(isOn: true, mode: .color, color: color)
        enqueue { $0 = Change(isOn: true, color: color) }
    }

    private func setGradient(_ gradient: LampGradient) {
        guard let state else { return }
        self.state = LampState(isOn: true, mode: gradient.mode, color: state.color, gradient: gradient)
        enqueue { $0 = Change(isOn: true, gradient: gradient) }
    }

    private func enqueue(_ update: (inout Change) -> Void) {
        guard let lamp else { return }
        revision += 1
        var change = pending ?? Change()
        update(&change)
        pending = change
        if sending == nil {
            sending = Task { await sendPending(to: lamp) }
        }
    }

    private func sendPending(to lamp: any LampControlling) async {
        defer { sending = nil }
        while let change = pending {
            pending = nil
            do {
                var result: LampState?
                // The color comes first and turns the lamp on by itself, so it never flashes the old color.
                if let color = change.color { result = try await lamp.setColor(color) }
                if let gradient = change.gradient { result = try await lamp.setGradient(gradient) }
                if let isOn = change.isOn, isOn != result?.isOn {
                    result = try await lamp.setPower(isOn).keepingGradient(of: result ?? confirmed)
                }
                guard let result else { continue }
                confirmed = result
                error = nil
                if pending == nil { state = result }
            } catch {
                pending = nil
                state = confirmed
                self.error = error as? TuyaError ?? .connectionClosed
            }
        }
    }

    private func accept(_ reported: LampState) {
        let state = reported.keepingGradient(of: confirmed)
        confirmed = state
        self.state = state
        error = nil
    }
}
