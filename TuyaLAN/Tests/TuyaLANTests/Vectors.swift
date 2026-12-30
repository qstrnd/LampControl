import CryptoKit
import Foundation
import Testing
@testable import TuyaLAN

/// Reference data written by `tools/generate_vectors.py` with TinyTuya.
struct Vectors: Decodable {
    struct Request: Decodable, CustomTestStringConvertible {
        let name: String
        let dps: [String: DPValue]?
        let sequence: UInt32
        let command: UInt32
        let payload: Hex
        let frame: Hex
        var testDescription: String { name }
    }

    struct Reply: Decodable, CustomTestStringConvertible {
        let name: String
        let command: UInt32
        let returnCode: UInt32
        let dps: [String: DPValue]?
        let frame: Hex
        var testDescription: String { name }
    }

    struct Handshake: Decodable {
        let startCommand: UInt32
        let localNonce: Hex
        let responseCommand: UInt32
        let response: Hex
        let responseFrame: Hex
        let finishCommand: UInt32
        let confirmation: Hex
        let sessionKey: Hex
    }

    let key: String
    let iv: Hex
    let timestamp: Int
    let requests: [Request]
    let replies: [Reply]
    let handshake: Handshake

    var localKey: LocalKey { get throws { try LocalKey(key) } }
    var symmetricKey: SymmetricKey { get throws { try localKey.symmetricKey } }
    var nonce: AES.GCM.Nonce { get throws { try AES.GCM.Nonce(data: iv.data) } }

    func request(_ name: String) throws -> Request { try #require(requests.first { $0.name == name }) }
    func reply(_ name: String) throws -> Reply { try #require(replies.first { $0.name == name }) }

    static let shared: Vectors = {
        let url = Bundle.module.url(forResource: "vectors", withExtension: "json")!
        return try! JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }()
}

/// Bytes stored as a hexadecimal string.
struct Hex: Decodable {
    let data: Data

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let digits = Array(try container.decode(String.self))
        let bytes = stride(from: 0, to: digits.count - 1, by: 2).compactMap {
            UInt8(String(digits[$0...$0 + 1]), radix: 16)
        }
        guard bytes.count * 2 == digits.count else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid hex")
        }
        data = Data(bytes)
    }
}
