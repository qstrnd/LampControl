import Foundation

/// Controls one lamp over the LAN.
///
/// The connection opens on first use and is kept for later calls. Lamps drop idle connections, so
/// a call that fails on a reused connection is repeated once on a new one. That is safe because
/// every command sets an absolute value. Calls run one at a time, in order.
public actor LampClient {
    /// The lowest brightness verified on the lamp (1%).
    public static let minimumBrightness = 10

    private let host: String
    private let port: UInt16
    private let localKey: LocalKey
    private let timeout: Duration

    private var active: (session: Session, transport: Transport)?
    private var points: DataPoints = [:]
    private var lastCall: Task<Void, Never>?

    public init(host: String, localKey: LocalKey, port: UInt16 = 6668, timeout: Duration = .seconds(5)) {
        self.host = host
        self.port = port
        self.localKey = localKey
        self.timeout = timeout
    }

    /// Reads the current state from the lamp.
    public func status() async throws -> LampState {
        try await serialized { try await $0.refresh() }
    }

    @discardableResult
    public func setPower(_ isOn: Bool) async throws -> LampState {
        try await serialized { try await $0.apply([DP.power: .bool(isOn)]) }
    }

    /// Sets the color, in color mode, and turns the lamp on: it ignores new colors while it is off.
    @discardableResult
    public func setColor(_ color: LampColor) async throws -> LampState {
        try await serialized {
            // The lamp ignores the color it has stored already, also while it shows a gradient instead.
            if $0.points[DP.color] == .string(color.dataPoint) {
                try await $0.apply(Self.changes(to: color.with(value: color.value > 500 ? color.value - 1 : color.value + 1)))
            }
            return try await $0.apply(Self.changes(to: color))
        }
    }

    private static func changes(to color: LampColor) -> DataPoints {
        [DP.power: .bool(true), DP.mode: .string(LampMode.color.rawValue), DP.color: .string(color.dataPoint)]
    }

    /// Shows a gradient and turns the lamp on.
    @discardableResult
    public func setGradient(_ gradient: LampGradient) async throws -> LampState {
        try await serialized {
            var state = try await $0.apply(gradient.points.merging([DP.power: .bool(true)]) { $1 })
            state.gradient = gradient
            return state
        }
    }

    /// Closes the connection. The next call opens a new one.
    public func disconnect() {
        active?.transport.close()
        active = nil
    }

    // MARK: - Commands

    private func refresh() async throws -> LampState {
        let reply = try await request(command: Command.query, payload: Message.query)
        points = try Message.dataPoints(from: reply.body)
        return try currentState()
    }

    @discardableResult
    private func apply(_ changes: DataPoints) async throws -> LampState {
        let payload = try Message.control(changes, timestamp: Int(Date().timeIntervalSince1970))
        let reply = try await request(command: Command.control, payload: payload)
        points.merge(reply.pushed) { $1 }
        points.merge(changes) { $1 }
        if let state = LampState(points) { return state }
        return try await refresh()
    }

    private func currentState() throws -> LampState {
        guard let state = LampState(points) else { throw TuyaError.unexpectedPayload }
        return state
    }

    // MARK: - Connection

    private func request(command: UInt32, payload: Data) async throws -> (body: Data, pushed: DataPoints) {
        if let active {
            do {
                return try await exchange(on: active, command: command, payload: payload)
            } catch let error as TuyaError {
                if case .deviceError = error { throw error }
                try Task.checkCancellation()  // otherwise a stale connection: use a new one below
            }
        }
        return try await exchange(on: connect(), command: command, payload: payload)
    }

    private func connect() async throws -> (session: Session, transport: Transport) {
        let transport = Transport(host: host, port: port)
        let localKey = localKey
        do {
            let session = try await transport.limited(to: timeout) { try await Session.open(over: transport, localKey: localKey) }
            active = (session, transport)
            return (session, transport)
        } catch TuyaError.timeout where transport.isLocalNetworkDenied {
            throw TuyaError.localNetworkDenied
        }
    }

    private func exchange(
        on connection: (session: Session, transport: Transport), command: UInt32, payload: Data
    ) async throws -> (body: Data, pushed: DataPoints) {
        let session = connection.session
        do {
            return try await connection.transport.limited(to: timeout) {
                try await session.exchange(command: command, payload: payload)
            }
        } catch {
            if active?.transport === connection.transport { active = nil }
            throw error
        }
    }

    /// Actors can interleave calls at every `await`, so calls are chained explicitly.
    private func serialized<T: Sendable>(
        _ operation: @escaping @Sendable (isolated LampClient) async throws -> T
    ) async throws -> T {
        let previous = lastCall
        let task = Task {
            await previous?.value
            try Task.checkCancellation()
            return try await operation(self)
        }
        lastCall = Task { _ = await task.result }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
