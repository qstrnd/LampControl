import CryptoKit
import Foundation

/// The LAN commands used with this lamp.
enum Command {
    static let sessionKeyStart: UInt32 = 0x03
    static let sessionKeyResponse: UInt32 = 0x04
    static let sessionKeyFinish: UInt32 = 0x05
    static let statusPush: UInt32 = 0x08
    static let control: UInt32 = 0x0d
    static let query: UInt32 = 0x10
}

/// A protocol 3.5 ("6699") frame:
///
///     prefix(4) reserved(2) sequence(4) command(4) length(4) | iv(12) ciphertext tag(16) | suffix(4)
///
/// Integers are big-endian. `length` covers iv, ciphertext and tag. The 14 header bytes after the
/// prefix are authenticated as additional data.
struct Frame: Equatable, Sendable {
    var sequence: UInt32
    var command: UInt32
    var payload: Data

    static let prefix: UInt32 = 0x0000_6699
    static let suffix: UInt32 = 0x0000_9966
    static let headerSize = 18
    static let suffixSize = 4
    static let ivSize = 12
    static let tagSize = 16
    /// Same sanity limit as TinyTuya; a larger length means a corrupt stream.
    static let maximumLength = 1440

    /// `nonce` is a parameter only so that output can be compared with known frames.
    func encoded(key: SymmetricKey, nonce: AES.GCM.Nonce = AES.GCM.Nonce()) throws -> Data {
        var data = Data()
        data.appendBigEndian(Self.prefix)
        data.append(contentsOf: [0, 0])
        data.appendBigEndian(sequence)
        data.appendBigEndian(command)
        data.appendBigEndian(UInt32(Self.ivSize + payload.count + Self.tagSize))
        let box = try AES.GCM.seal(payload, using: key, nonce: nonce, authenticating: data.dropFirst(4))
        data.append(contentsOf: nonce)
        data.append(box.ciphertext)
        data.append(box.tag)
        data.appendBigEndian(Self.suffix)
        return data
    }

    struct Header: Equatable, Sendable {
        var sequence: UInt32
        var command: UInt32
        var length: Int
        /// Bytes that follow the header, including the suffix.
        var remaining: Int { length + Frame.suffixSize }

        init(_ data: Data) throws {
            let bytes = Data(data)
            guard bytes.count == Frame.headerSize, bytes.bigEndianUInt32(at: 0) == Frame.prefix else {
                throw TuyaError.malformedFrame
            }
            sequence = bytes.bigEndianUInt32(at: 6)
            command = bytes.bigEndianUInt32(at: 10)
            let length = Int(bytes.bigEndianUInt32(at: 14))
            guard (Frame.ivSize + Frame.tagSize...Frame.maximumLength).contains(length) else {
                throw TuyaError.malformedFrame
            }
            self.length = length
        }
    }

    init(sequence: UInt32, command: UInt32, payload: Data) {
        self.sequence = sequence
        self.command = command
        self.payload = payload
    }

    /// Decodes and authenticates one complete frame.
    init(decoding data: Data, key: SymmetricKey) throws {
        let bytes = Data(data)
        let header = try Header(bytes.prefix(Self.headerSize))
        guard bytes.count == Self.headerSize + header.remaining,
              bytes.bigEndianUInt32(at: bytes.count - Self.suffixSize) == Self.suffix else {
            throw TuyaError.malformedFrame
        }
        do {
            let box = try AES.GCM.SealedBox(combined: bytes[Self.headerSize..<Self.headerSize + header.length])
            payload = try AES.GCM.open(box, using: key, authenticating: bytes[4..<Self.headerSize])
        } catch {
            throw TuyaError.authenticationFailed
        }
        sequence = header.sequence
        command = header.command
    }
}

extension Data {
    mutating func appendBigEndian(_ value: UInt32) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    /// `offset` counts from the start of the data, whatever its start index is.
    func bigEndianUInt32(at offset: Int) -> UInt32 {
        self[(startIndex + offset)..<(startIndex + offset + 4)].reduce(0) { $0 << 8 | UInt32($1) }
    }
}
