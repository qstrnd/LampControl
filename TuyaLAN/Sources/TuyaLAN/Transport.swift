import Foundation
import Network
import os

/// A TCP connection with async calls. `close()` makes any pending call throw.
final class Transport: Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "TuyaLAN.Transport")

    init(host: String, port: UInt16) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port)!,
            using: NWParameters(tls: nil, tcp: tcp)
        )
    }

    /// While true, a connection attempt is failing because of the user's local network setting.
    var isLocalNetworkDenied: Bool {
        connection.currentPath?.unsatisfiedReason == .localNetworkDenied
    }

    func open() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<Void, any Error>?>(initialState: continuation)
            @Sendable func finish(_ result: Result<Void, TuyaError>) {
                let continuation = pending.withLock { value in
                    defer { value = nil }
                    return value
                }
                continuation?.resume(with: result.mapError { $0 as any Error })
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(.success(()))
                case .failed(let error):
                    finish(.failure(.connectionFailed(error.localizedDescription)))
                case .waiting(let error) where error == .posix(.ECONNREFUSED):
                    finish(.failure(.connectionFailed(error.localizedDescription)))
                case .cancelled:
                    finish(.failure(.connectionClosed))
                default:
                    break  // `.waiting` can still recover, for example after the permission prompt
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if error == nil {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: TuyaError.connectionClosed)
                }
            })
        }
    }

    func receive(exactly count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
                if let data, data.count == count {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: TuyaError.connectionClosed)
                }
            }
        }
    }

    /// Runs `operation`, which uses this connection, with a timeout. On timeout, cancellation or any
    /// error the connection is closed, which also ends a pending read.
    func limited<T: Sendable>(
        to timeout: Duration, _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw TuyaError.timeout
            }
            defer { group.cancelAll() }
            do {
                return try await group.next()!
            } catch {
                close()
                throw error
            }
        }
    }

    func close() {
        connection.cancel()
    }
}
