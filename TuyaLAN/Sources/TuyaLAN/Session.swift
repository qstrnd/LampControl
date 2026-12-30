import CryptoKit
import Foundation

/// One authenticated connection to the lamp. Handles a single exchange at a time.
actor Session {
    private let transport: Transport
    private var key: SymmetricKey
    private var sequence: UInt32 = 0

    private init(transport: Transport, key: SymmetricKey) {
        self.transport = transport
        self.key = key
    }

    static func open(over transport: Transport, localKey: LocalKey) async throws -> Session {
        try await transport.open()
        let session = Session(transport: transport, key: localKey.symmetricKey)
        try await session.negotiate(localKey: localKey)
        return session
    }

    /// Sends a command and waits for the reply to it. Status pushes that arrive before the reply
    /// are returned in `pushed`.
    func exchange(command: UInt32, payload: Data) async throws -> (body: Data, pushed: DataPoints) {
        try await send(command: command, payload: payload)
        var pushed: DataPoints = [:]
        while true {
            let frame = try await receive()
            if frame.command == command {
                let (code, body) = try Message.splitReturnCode(frame.payload)
                guard code == 0 else { throw TuyaError.deviceError(code: code) }
                return (body, pushed)
            }
            if frame.command == Command.statusPush,
               let body = try? Message.splitReturnCode(frame.payload).body,
               let points = try? Message.dataPoints(from: body) {
                pushed.merge(points) { $1 }
            }
        }
    }

    private func negotiate(localKey: LocalKey) async throws {
        let handshake = SessionHandshake(localKey: localKey)
        try await send(command: Command.sessionKeyStart, payload: handshake.localNonce)
        let frame: Frame
        do {
            frame = try await receive()
        } catch TuyaError.connectionClosed {
            throw TuyaError.handshakeFailed  // the lamp hangs up when the local key is wrong
        }
        guard frame.command == Command.sessionKeyResponse else { throw TuyaError.handshakeFailed }
        let result = try handshake.finish(response: Message.splitReturnCode(frame.payload).body)
        try await send(command: Command.sessionKeyFinish, payload: result.confirmation)
        key = result.sessionKey
    }

    private func send(command: UInt32, payload: Data) async throws {
        sequence += 1
        let frame = Frame(sequence: sequence, command: command, payload: payload)
        try await transport.send(frame.encoded(key: key))
    }

    private func receive() async throws -> Frame {
        let head = try await transport.receive(exactly: Frame.headerSize)
        let rest = try await transport.receive(exactly: Frame.Header(head).remaining)
        return try Frame(decoding: head + rest, key: key)
    }
}
