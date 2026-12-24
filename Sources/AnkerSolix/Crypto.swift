import CommonCrypto
import CryptoKit
import Foundation

/// The only file that touches Apple's crypto. Everything else calls these functions with plain
/// bytes, so porting to another platform means replacing this file.
enum Crypto {
    struct Failure: Error {}

    /// A new P-256 private key, as its 32-byte scalar.
    static func makePrivateKey() -> [UInt8] {
        Array(P256.KeyAgreement.PrivateKey().rawRepresentation)
    }

    /// The public point as `X || Y`, 64 bytes without the usual `04` prefix.
    static func publicKey(for privateKey: [UInt8]) throws -> [UInt8] {
        Array(try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey).publicKey.rawRepresentation)
    }

    /// The 32-byte ECDH secret. Throws when `publicKey` is not a point on the curve.
    static func sharedSecret(privateKey: [UInt8], publicKey: [UInt8]) throws -> [UInt8] {
        let secret = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
            .sharedSecretFromKeyAgreement(with: .init(rawRepresentation: publicKey))
        return secret.withUnsafeBytes(Array.init)
    }

    /// AES-GCM. Returns the ciphertext followed by its 16-byte tag.
    static func sealGCM(
        _ payload: [UInt8], key: [UInt8], nonce: [UInt8], authenticating data: [UInt8]
    ) throws -> [UInt8] {
        let box = try AES.GCM.seal(
            payload, using: SymmetricKey(data: key), nonce: .init(data: nonce), authenticating: data
        )
        return Array(box.ciphertext + box.tag)
    }

    static func openGCM(
        _ sealed: [UInt8], key: [UInt8], nonce: [UInt8], authenticating data: [UInt8]
    ) throws -> [UInt8] {
        guard sealed.count >= 16 else { throw Failure() }
        let box = try AES.GCM.SealedBox(
            nonce: .init(data: nonce), ciphertext: sealed.dropLast(16), tag: sealed.suffix(16)
        )
        return Array(try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: data))
    }

    /// AES-CBC with PKCS#7 padding.
    static func encryptCBC(_ payload: [UInt8], key: [UInt8], iv: [UInt8]) throws -> [UInt8] {
        let padding = kCCBlockSizeAES128 - payload.count % kCCBlockSizeAES128
        let padded = payload + Array(repeating: UInt8(padding), count: padding)
        return try cbc(CCOperation(kCCEncrypt), padded, key: key, iv: iv)
    }

    /// Checks the padding by hand: CommonCrypto does not report a wrong one.
    static func decryptCBC(_ sealed: [UInt8], key: [UInt8], iv: [UInt8]) throws -> [UInt8] {
        let padded = try cbc(CCOperation(kCCDecrypt), sealed, key: key, iv: iv)
        guard let padding = padded.last.map(Int.init), (1...kCCBlockSizeAES128).contains(padding),
              padded.suffix(padding).allSatisfy({ $0 == padding })
        else { throw Failure() }
        return padded.dropLast(padding)
    }

    private static func cbc(_ operation: CCOperation, _ input: [UInt8], key: [UInt8], iv: [UInt8]) throws -> [UInt8] {
        // CommonCrypto reads a whole block from `iv` without knowing its length.
        guard iv.count == kCCBlockSizeAES128 else { throw Failure() }
        var output = [UInt8](repeating: 0, count: input.count)
        var written = 0
        let status = CCCrypt(
            operation, CCAlgorithm(kCCAlgorithmAES), 0,
            key, key.count, iv, input, input.count, &output, output.count, &written
        )
        guard status == kCCSuccess, written == input.count else { throw Failure() }
        return output
    }
}
