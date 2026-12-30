import Foundation

/// Finds lamps without listening for broadcasts, which on iOS needs a special entitlement.
///
/// Lamps don't reveal who they are over TCP, but accept only their own key. Trying the known keys
/// on every device with an open Tuya port therefore also tells which lamp has which address.
public struct LampFinder: Sendable {
    private let port: UInt16
    private let probeTimeout: Duration
    private let handshakeTimeout: Duration
    private let concurrency: Int

    /// The defaults try a usual home network all at once: that is quickest, and leaves time for lamps
    /// that miss the first packet.
    public init(
        port: UInt16 = 6668, probeTimeout: Duration = .milliseconds(2500),
        handshakeTimeout: Duration = .seconds(4), concurrency: Int = 256
    ) {
        self.port = port
        self.probeTimeout = probeTimeout
        self.handshakeTimeout = handshakeTimeout
        self.concurrency = concurrency
    }

    /// The addresses among `hosts` that accept connections on the Tuya port.
    public func openHosts(among hosts: [String]) async throws -> [String] {
        try await withThrowingTaskGroup(of: String?.self) { group in
            var remaining = hosts.makeIterator()
            var found: [String] = []
            func startNext() {
                guard let host = remaining.next() else { return }
                group.addTask { try await isOpen(host) ? host : nil }
            }
            for _ in 0..<concurrency { startNext() }
            while let result = try await group.next() {
                if let result { found.append(result) }
                startNext()
            }
            return found
        }
    }

    /// Whether the device at `host` is a lamp with this key.
    public func accepts(_ key: LocalKey, host: String) async -> Bool {
        for _ in 0..<2 {
            let transport = Transport(host: host, port: port)
            defer { transport.close() }
            do {
                _ = try await transport.limited(to: handshakeTimeout) {
                    try await Session.open(over: transport, localKey: key)
                }
                return true
            } catch TuyaError.timeout where !Task.isCancelled {
                continue  // busy; a wrong key is refused instead
            } catch {
                return false
            }
        }
        return false
    }

    private func isOpen(_ host: String) async throws -> Bool {
        let transport = Transport(host: host, port: port)
        defer { transport.close() }
        do {
            try await transport.limited(to: probeTimeout) { try await transport.open() }
            return true
        } catch {
            try Task.checkCancellation()
            if transport.isLocalNetworkDenied { throw TuyaError.localNetworkDenied }
            return false
        }
    }
}
