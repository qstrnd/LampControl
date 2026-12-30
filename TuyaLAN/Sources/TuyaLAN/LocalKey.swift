import CryptoKit
import Foundation

/// The lamp's 16-byte local key. Printing, dumping or interpolating it never reveals the value.
public struct LocalKey: Equatable, Sendable {
    let symmetricKey: SymmetricKey

    public init(_ string: String) throws {
        guard let bytes = string.data(using: .isoLatin1), bytes.count == 16 else {
            throw TuyaError.invalidLocalKey
        }
        symmetricKey = SymmetricKey(data: bytes)
    }
}

extension LocalKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "LocalKey(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
