import Foundation

/// Everything that can go wrong while talking to the lamp. No case carries key material.
public enum TuyaError: Error, Equatable, Sendable {
    /// The local key is not exactly 16 single-byte characters.
    case invalidLocalKey
    /// The lamp did not accept or answer in time.
    case timeout
    case connectionFailed(String)
    case connectionClosed
    /// iOS denied this app access to the local network.
    case localNetworkDenied
    /// The bytes received are not a valid protocol 3.5 frame.
    case malformedFrame
    /// A frame failed authentication. During the handshake this usually means a wrong local key.
    case authenticationFailed
    case handshakeFailed
    /// The lamp rejected a command with this return code.
    case deviceError(code: UInt32)
    case unexpectedPayload
}

extension TuyaError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidLocalKey: "The local key must be exactly 16 characters."
        case .timeout: "The lamp did not respond in time."
        case .connectionFailed: "Could not connect to the lamp. Check its IP address."
        case .connectionClosed: "The lamp closed the connection."
        case .localNetworkDenied: "Local network access is turned off for this app."
        case .malformedFrame: "The lamp sent data that is not Tuya protocol 3.5."
        case .authenticationFailed, .handshakeFailed: "Could not authenticate with the lamp. Check the local key."
        case .deviceError(let code): "The lamp rejected the command (code \(code))."
        case .unexpectedPayload: "The lamp sent an unexpected reply."
        }
    }
}
