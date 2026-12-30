import Observation
import TuyaLAN

/// The lamp operations the app uses. `LampClient` is the real one; tests use a fake.
protocol LampControlling: Sendable {
    func status() async throws -> LampState
    func setPower(_ isOn: Bool) async throws -> LampState
    func setColor(_ color: LampColor) async throws -> LampState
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
    /// The state to show, including changes that are still on their way. Nil until first read.
    private(set) var state: LampState?
    /// The last failure; cleared by the next success.
    private(set) var error: TuyaError?

    /// False until the lamp's address is known.
    var isConfigured: Bool { lamp != nil }
    /// Whether the last contact with the lamp worked.
    var isReachable: Bool { state != nil && error == nil }

    private struct Change {
        var isOn: Bool?
        var color: LampColor?
    }

    private var lamp: (any LampControlling)?
    /// The last state the lamp itself reported; shown again when a change fails.
    @ObservationIgnored private var confirmed: LampState?
    @ObservationIgnored private var pending: Change?
    @ObservationIgnored private var sending: Task<Void, Never>?
    /// Grows with every change, so that a status read before it can be recognized as outdated.
    @ObservationIgnored private var revision = 0

    init(lamp: (any LampControlling)? = nil) {
        self.lamp = lamp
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
        await sending?.value
        guard !Task.isCancelled else { return }
        await lamp?.disconnect()
    }

    // MARK: - Changing

    func setPower(_ isOn: Bool) {
        guard state != nil else { return }
        state?.isOn = isOn
        enqueue { $0.isOn = isOn }
    }

    func setBrightness(_ brightness: Int) {
        guard let state else { return }
        setColor(state.color(withBrightness: brightness))
    }

    /// Changes hue and saturation and keeps the brightness.
    func setHue(_ hue: Int, saturation: Int) {
        guard let state else { return }
        setColor(LampColor(
            hue: hue, saturation: saturation, value: max(state.brightness, LampClient.minimumBrightness)))
    }

    private func setColor(_ color: LampColor) {
        guard color != state?.color || state?.mode != .color else { return }
        state?.color = color
        state?.mode = .color
        enqueue { $0.color = color }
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
                if let isOn = change.isOn { result = try await lamp.setPower(isOn) }
                if let color = change.color { result = try await lamp.setColor(color) }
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

    private func accept(_ state: LampState) {
        confirmed = state
        self.state = state
        error = nil
    }
}
