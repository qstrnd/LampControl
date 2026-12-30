import CryptoKit
import Foundation
import Testing
@testable import TuyaLAN

struct FrameTests {
    let vectors = Vectors.shared

    @Test("Encoding gives TinyTuya's exact bytes", arguments: Vectors.shared.requests)
    func encode(request: Vectors.Request) throws {
        let frame = Frame(sequence: request.sequence, command: request.command, payload: request.payload.data)
        #expect(try frame.encoded(key: vectors.symmetricKey, nonce: vectors.nonce) == request.frame.data)
    }

    @Test("Decodes TinyTuya's frames", arguments: Vectors.shared.requests)
    func decode(request: Vectors.Request) throws {
        let frame = try Frame(decoding: request.frame.data, key: vectors.symmetricKey)
        #expect(frame == Frame(sequence: request.sequence, command: request.command, payload: request.payload.data))
    }

    @Test func headerTellsHowManyBytesFollow() throws {
        let data = try vectors.reply("status").frame.data
        let header = try Frame.Header(data.prefix(Frame.headerSize))
        #expect(header.remaining == data.count - Frame.headerSize)
    }

    @Test func decodesDataWithNonZeroStartIndex() throws {
        let data = try vectors.reply("status").frame.data
        let slice = (Data([1, 2, 3]) + data).dropFirst(3)
        #expect(try Frame(decoding: slice, key: vectors.symmetricKey) == Frame(decoding: data, key: vectors.symmetricKey))
    }

    @Test func usesFreshNonceForEveryFrame() throws {
        let frame = Frame(sequence: 1, command: Command.query, payload: Message.query)
        #expect(try frame.encoded(key: vectors.symmetricKey) != frame.encoded(key: vectors.symmetricKey))
    }

    @Test("Any changed header, IV, ciphertext or tag byte is rejected")
    func rejectsTampering() throws {
        let data = try vectors.request("color").frame.data
        let key = try vectors.symmetricKey
        for index in data.indices {
            var changed = data
            changed[index] ^= 1
            #expect(throws: TuyaError.self, "byte \(index)") { try Frame(decoding: changed, key: key) }
        }
    }

    @Test func rejectsWrongKey() throws {
        let data = try vectors.request("query").frame.data
        #expect(throws: TuyaError.authenticationFailed) {
            try Frame(decoding: data, key: SymmetricKey(size: .bits128))
        }
    }

    @Test func rejectsIncompleteFrames() throws {
        let data = try vectors.request("query").frame.data
        let key = try vectors.symmetricKey
        for count in 0..<data.count {
            #expect(throws: TuyaError.malformedFrame, "\(count) bytes") {
                try Frame(decoding: data.prefix(count), key: key)
            }
        }
    }

    @Test("Implausible lengths are rejected before reading more", arguments: [0, 27, 1441, UInt32.max])
    func rejectsLength(length: UInt32) throws {
        var header = try vectors.request("query").frame.data.prefix(14)
        header.appendBigEndian(length)
        #expect(throws: TuyaError.malformedFrame) { try Frame.Header(header) }
    }
}
