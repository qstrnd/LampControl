import CryptoKit
import Foundation
import Testing
@testable import TuyaLAN

struct SessionHandshakeTests {
    let vectors = Vectors.shared
    var expected: Vectors.Handshake { vectors.handshake }

    @Test func commandsMatchTinyTuya() {
        #expect(Command.sessionKeyStart == expected.startCommand)
        #expect(Command.sessionKeyResponse == expected.responseCommand)
        #expect(Command.sessionKeyFinish == expected.finishCommand)
    }

    @Test func derivesTinyTuyasConfirmationAndSessionKey() throws {
        let frame = try Frame(decoding: expected.responseFrame.data, key: vectors.symmetricKey)
        let response = try Message.splitReturnCode(frame.payload).body
        #expect(response == expected.response.data)

        let handshake = try SessionHandshake(localKey: vectors.localKey, localNonce: expected.localNonce.data)
        let result = try handshake.finish(response: response)
        #expect(result.confirmation == expected.confirmation.data)
        #expect(result.sessionKey == SymmetricKey(data: expected.sessionKey.data))
    }

    @Test func rejectsResponseToAnotherNonce() throws {
        let handshake = try SessionHandshake(localKey: vectors.localKey, localNonce: Data(count: 16))
        #expect(throws: TuyaError.handshakeFailed) { try handshake.finish(response: expected.response.data) }
    }

    @Test func rejectsWrongLocalKey() throws {
        let handshake = try SessionHandshake(
            localKey: LocalKey("another-16b-key!"), localNonce: expected.localNonce.data)
        #expect(throws: TuyaError.handshakeFailed) { try handshake.finish(response: expected.response.data) }
    }

    @Test func rejectsShortResponse() throws {
        let handshake = try SessionHandshake(localKey: vectors.localKey, localNonce: expected.localNonce.data)
        #expect(throws: TuyaError.handshakeFailed) {
            try handshake.finish(response: expected.response.data.prefix(47))
        }
    }

    @Test func usesFreshNonceForEverySession() throws {
        let key = try vectors.localKey
        let first = SessionHandshake(localKey: key).localNonce
        #expect(first.count == 16)
        #expect(first != SessionHandshake(localKey: key).localNonce)
    }
}
