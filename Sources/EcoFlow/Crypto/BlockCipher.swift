// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.

/// An AES key with the two padding styles the stations use.
struct BlockCipher {
    let key: Bytes
    let iv: Bytes

    func encryptPKCS7(_ plaintext: Bytes) -> Bytes {
        let padding = aesBlockSize - plaintext.count % aesBlockSize
        return aesEncrypt(plaintext + Bytes(repeating: UInt8(padding), count: padding), key: key, iv: iv)
    }

    /// Ignores a trailing partial block, as the firmware does, and keeps the padding when it is not
    /// valid PKCS7, because some frames carry none.
    func decryptPKCS7(_ ciphertext: Bytes) -> Bytes {
        let plaintext = decrypt(ciphertext)
        guard let padding = plaintext.last, (1...UInt8(aesBlockSize)).contains(padding),
              plaintext.suffix(Int(padding)).allSatisfy({ $0 == padding })
        else { return plaintext }
        return Bytes(plaintext.dropLast(Int(padding)))
    }

    func encryptZeroPadded(_ plaintext: Bytes) -> Bytes {
        let padded = plaintext.count.roundedUp(toMultipleOf: aesBlockSize)
        return aesEncrypt(plaintext + Bytes(repeating: 0, count: padded - plaintext.count), key: key, iv: iv)
    }

    /// Decrypts whole blocks and leaves any padding in place.
    func decrypt(_ ciphertext: Bytes) -> Bytes {
        aesDecrypt(Bytes(ciphertext.dropLast(ciphertext.count % aesBlockSize)), key: key, iv: iv)
    }
}

extension Int {
    func roundedUp(toMultipleOf step: Int) -> Int { (self + step - 1) / step * step }
}
