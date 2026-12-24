import Testing
@testable import EcoFlow

struct CryptoTests {
    /// GEC 2 test vector for secp160r1.
    @Test func keyExchangeMatchesPublishedVector() throws {
        let alice = try #require(Secp160r1.KeyPair(privateKey: hex("aa374ffc3ce144e6b073307972cb6d57b2a4e982")))
        let bob = try #require(Secp160r1.KeyPair(privateKey: hex("45fb58a92a17ad4b15101c66e74f277e2b460866")))
        #expect(alice.publicKey == hex(
            "51b4496fecc406ed0e75a24a3c03206251419dc0c28dcb4b73a514b468d793894f381ccc1756aa6c"))
        let secret = hex("ca7c0f8c3ffa87a96e1b74ac8e6af594347bb40a")
        #expect(alice.sharedSecret(with: bob.publicKey) == secret)
        #expect(bob.sharedSecret(with: alice.publicKey) == secret)
    }

    @Test func randomPairsAgree() {
        for _ in 0..<5 {
            let (one, other) = (Secp160r1.KeyPair(), Secp160r1.KeyPair())
            #expect(one.sharedSecret(with: other.publicKey) == other.sharedSecret(with: one.publicKey))
        }
    }

    @Test func rejectsKeysOffTheCurve() {
        let pair = Secp160r1.KeyPair()
        var damaged = pair.publicKey
        damaged[39] ^= 1
        for key in [damaged, Bytes(repeating: 0, count: 40), Bytes(repeating: 0xFF, count: 40), Bytes(pair.publicKey.dropLast()), []] {
            #expect(pair.sharedSecret(with: key) == nil)
        }
        #expect(Secp160r1.KeyPair(privateKey: Bytes(repeating: 0, count: 20)) == nil)
    }

    /// NIST SP 800-38A, F.2.1.
    @Test func encryptsLikeTheStandard() {
        let key = hex("2b7e151628aed2a6abf7158809cf4f3c"), iv = Bytes(0..<16)
        let plaintext = hex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51")
        let ciphertext = hex("7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b2")
        #expect(aesEncrypt(plaintext, key: key, iv: iv) == ciphertext)
        #expect(aesDecrypt(ciphertext, key: key, iv: iv) == plaintext)
    }

    @Test(arguments: [0, 1, 15, 16, 17, 40]) func paddingRoundTrips(count: Int) {
        let cipher = BlockCipher(key: Bytes(0..<16), iv: Bytes(16..<32))
        let message = Bytes(repeating: 7, count: count)
        #expect(cipher.decryptPKCS7(cipher.encryptPKCS7(message)) == message)
        #expect(cipher.decrypt(cipher.encryptZeroPadded(message)).prefix(count) == message[...])
    }

    @Test func toleratesOddCiphertext() {
        let cipher = BlockCipher(key: Bytes(0..<16), iv: Bytes(16..<32))
        let block = cipher.encryptZeroPadded(Bytes(repeating: 0xEE, count: 16))
        #expect(cipher.decryptPKCS7(block + [1, 2, 3]) == Bytes(repeating: 0xEE, count: 16))
        #expect(cipher.decryptPKCS7([1, 2, 3]).isEmpty)
    }

    @Test func keyTableIsComplete() {
        #expect(keyTable.count == 65_280)
        #expect(md5(keyTable) == hex(keyTableMD5))
    }

    @Test func seedOutsideTheTableIsRejected() {
        let random = Bytes(0..<16)[...]
        #expect(SessionKeyChannel.sessionKey(random: random, seed: (0, 1)) != nil)
        #expect(SessionKeyChannel.sessionKey(random: random, seed: (0, 0)) == nil)
        #expect(SessionKeyChannel.sessionKey(random: random, seed: (255, 255)) == nil)
    }
}
