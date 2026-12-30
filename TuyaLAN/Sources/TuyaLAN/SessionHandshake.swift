import CryptoKit
import Foundation

/// Agrees on the per-connection session key:
///
/// 1. We send a random 16-byte nonce.
/// 2. The lamp answers with its own nonce and HMAC(localKey, our nonce).
/// 3. We send HMAC(localKey, lamp nonce).
///
/// The session key is `ourNonce XOR lampNonce`, encrypted with AES-GCM under the local key.
struct SessionHandshake {
    let localKey: SymmetricKey
    let localNonce: Data

    init(localKey: LocalKey) {
        self.init(localKey: localKey, localNonce: SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) })
    }

    init(localKey: LocalKey, localNonce: Data) {
        precondition(localNonce.count == 16)
        self.localKey = localKey.symmetricKey
        self.localNonce = localNonce
    }

    /// Checks the lamp's answer (without its return code) and derives the final message and key.
    func finish(response: Data) throws -> (confirmation: Data, sessionKey: SymmetricKey) {
        let response = Data(response)
        guard response.count >= 48 else { throw TuyaError.handshakeFailed }
        let remoteNonce = response[0..<16]
        guard HMAC<SHA256>.isValidAuthenticationCode(
            response[16..<48], authenticating: localNonce, using: localKey
        ) else {
            throw TuyaError.handshakeFailed
        }
        let confirmation = Data(HMAC<SHA256>.authenticationCode(for: remoteNonce, using: localKey))
        let mixed = Data(zip(localNonce, remoteNonce).map { $0 ^ $1 })
        let box = try AES.GCM.seal(mixed, using: localKey, nonce: AES.GCM.Nonce(data: localNonce.prefix(12)))
        return (confirmation, SymmetricKey(data: box.ciphertext))
    }
}
