// The only file that touches Apple's crypto frameworks. To build elsewhere, replace these functions.
import CommonCrypto
import CryptoKit

let aesBlockSize = 16

func md5(_ data: Bytes) -> Bytes {
    Bytes(Insecure.MD5.hash(data: data))
}

/// AES-128-CBC without padding. The length of `blocks` must be a multiple of 16.
func aesEncrypt(_ blocks: Bytes, key: Bytes, iv: Bytes) -> Bytes {
    aes(kCCEncrypt, blocks, key: key, iv: iv)
}

/// AES-128-CBC without padding. The length of `blocks` must be a multiple of 16.
func aesDecrypt(_ blocks: Bytes, key: Bytes, iv: Bytes) -> Bytes {
    aes(kCCDecrypt, blocks, key: key, iv: iv)
}

private func aes(_ operation: Int, _ blocks: Bytes, key: Bytes, iv: Bytes) -> Bytes {
    // Checked here because CommonCrypto reads 16 bytes from both, whatever their real length.
    precondition(key.count == kCCKeySizeAES128 && iv.count == kCCBlockSizeAES128)
    var output = Bytes(repeating: 0, count: blocks.count)
    var written = 0
    let status = CCCrypt(
        CCOperation(operation), CCAlgorithm(kCCAlgorithmAES), CCOptions(0),
        key, key.count, iv, blocks, blocks.count, &output, output.count, &written)
    precondition(status == kCCSuccess && written == blocks.count, "AES needs whole blocks")
    return output
}
