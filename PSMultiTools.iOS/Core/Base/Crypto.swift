import CommonCrypto
import CryptoKit
import Foundation

/// A checksum that takes its data in pieces.
protocol Digest: AnyObject {
    func update(_ data: UnsafeRawBufferPointer)

    /// The result. Nothing can be added after that.
    func digest() -> [UInt8]
}

extension Digest {
    func update(_ data: [UInt8], offset: Int = 0, count: Int? = nil) {
        let count = count ?? data.count - offset
        if count > 0 { data.withUnsafeBytes { update(UnsafeRawBufferPointer(rebasing: $0[offset..<offset + count])) } }
    }
}

private final class HashDigest<H: HashFunction>: Digest {
    private var hash = H()

    func update(_ data: UnsafeRawBufferPointer) { hash.update(bufferPointer: data) }

    func digest() -> [UInt8] { Array(hash.finalize()) }
}

/// Creates checksums that run over large files.
enum Digests {
    static func md5() -> Digest { HashDigest<Insecure.MD5>() }

    static func sha1() -> Digest { HashDigest<Insecure.SHA1>() }

    static func sha256() -> Digest { HashDigest<SHA256>() }

    static func sha512() -> Digest { HashDigest<SHA512>() }
}

private func hash(_ digest: Digest, _ parts: [[UInt8]]) -> [UInt8] {
    parts.forEach { digest.update($0) }
    return digest.digest()
}

func sha1(_ parts: [UInt8]...) -> [UInt8] { hash(Digests.sha1(), parts) }

func md5(_ parts: [UInt8]...) -> [UInt8] { hash(Digests.md5(), parts) }

func sha256(_ parts: [UInt8]...) -> [UInt8] { hash(Digests.sha256(), parts) }

func hmacSha1(_ key: [UInt8], _ data: [UInt8]) -> [UInt8] { Array(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: SymmetricKey(data: key))) }

func hmacSha256(_ key: [UInt8], _ data: [UInt8]) -> [UInt8] { Array(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key))) }

/// AES on blocks of 16 bytes without padding, each block on its own. Not for several threads at the same time.
final class AesEcb {
    private var cryptor: CCCryptorRef?

    init(key: [UInt8], decrypt: Bool) {
        let status = CCCryptorCreate(CCOperation(decrypt ? kCCDecrypt : kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), key, key.count, nil, &cryptor)
        precondition(status == kCCSuccess, "AES does not take a key of \(key.count) bytes.")
    }

    deinit { CCCryptorRelease(cryptor) }

    /// The number of bytes is a multiple of 16. Source and target can be the same.
    func process(_ source: UnsafeRawPointer, _ count: Int, _ target: UnsafeMutableRawPointer) {
        if count == 0 { return }
        var moved = 0
        let status = CCCryptorUpdate(cryptor, source, count, target, count, &moved)
        precondition(status == kCCSuccess && moved == count)
    }

    func process(_ data: [UInt8]) -> [UInt8] {
        var result = data
        process(&result, offset: 0, count: data.count)
        return result
    }

    /// Changes a part of the list in place.
    func process(_ data: inout [UInt8], offset: Int, count: Int) {
        precondition(offset >= 0 && count >= 0 && offset + count <= data.count)
        if count > 0 { data.withUnsafeMutableBytes { process($0.baseAddress! + offset, count, $0.baseAddress! + offset) } }
    }
}

/// AES-CBC without padding for a complete piece of data.
func aesCbc(_ key: [UInt8], _ iv: [UInt8], _ data: [UInt8], _ decrypt: Bool, offset: Int = 0, count: Int? = nil) -> [UInt8] {
    let count = count ?? data.count - offset
    precondition(iv.count == 16 && count % 16 == 0 && offset >= 0 && offset + count <= data.count)
    if count == 0 { return [] }
    var result = bytes(count)
    var moved = 0
    let status = data.withUnsafeBytes { source in
        CCCrypt(CCOperation(decrypt ? kCCDecrypt : kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), 0, key, key.count, iv, source.baseAddress! + offset, count, &result, count, &moved)
    }
    precondition(status == kCCSuccess && moved == count)
    return result
}

/// AES in counter mode with access to any position. The counter grows by one for every 16 bytes. Can be used from several threads.
final class AesCtr: @unchecked Sendable {
    private let key: [UInt8]
    private let high: UInt64
    private let low: UInt64

    init(key: [UInt8], counter: [UInt8]) {
        self.key = key
        high = UInt64(bitPattern: Int64(counter.i64be(0)))
        low = UInt64(bitPattern: Int64(counter.i64be(8)))
    }

    /// Decrypts or encrypts data that belongs to a position of the stream.
    func process(_ position: Int, _ data: inout [UInt8], offset: Int = 0, count: Int? = nil) {
        let count = count ?? data.count - offset
        precondition(offset >= 0 && count >= 0 && offset + count <= data.count)
        if count > 0 { data.withUnsafeMutableBytes { process(position, $0.baseAddress! + offset, count) } }
    }

    func process(_ position: Int, _ data: UnsafeMutableRawPointer, _ count: Int) {
        if count == 0 { return }
        let (sum, isOver) = low.addingReportingOverflow(UInt64(position >> 4))
        // The system only counts in the lower half, so a piece ends where this half starts again at zero.
        let blocksLeft = UInt64.max - sum
        if blocksLeft < UInt64(count) {
            let part = (Int(blocksLeft) + 1) * 16 - (position & 15)
            if part < count {
                process(position, data, part)
                return process(position + part, data + part, count - part)
            }
        }
        var counter = bytes(16)
        counter.putI64be(0, Int(truncatingIfNeeded: isOver ? high &+ 1 : high))
        counter.putI64be(8, Int(truncatingIfNeeded: sum))
        var cryptor: CCCryptorRef?
        CCCryptorCreateWithMode(CCOperation(kCCEncrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES), CCPadding(ccNoPadding), counter, key, key.count, nil, 0, 0, CCModeOptions(kCCModeOptionCTR_BE), &cryptor)
        defer { CCCryptorRelease(cryptor) }
        var moved = 0
        let skip = position & 15
        if skip > 0 {
            var trash = bytes(16)
            CCCryptorUpdate(cryptor, bytes(skip), skip, &trash, 16, &moved)
        }
        let status = CCCryptorUpdate(cryptor, data, count, data, count, &moved)
        precondition(status == kCCSuccess && moved == count)
    }
}

/// AES-XTS-128 as the file systems of the consoles use it. Not for several threads at the same time.
final class AesXts {
    private let blocks: AesEcb
    private let tweaks: AesEcb
    private var mask: [UInt64] = []

    init(dataKey: [UInt8], tweakKey: [UInt8], decrypt: Bool) {
        blocks = AesEcb(key: dataKey, decrypt: decrypt)
        tweaks = AesEcb(key: tweakKey, decrypt: false)
    }

    /// Changes one sector in place. The size is a multiple of 16.
    func process(_ sector: Int, _ data: inout [UInt8], _ offset: Int, _ count: Int) {
        precondition(offset >= 0 && count >= 0 && offset + count <= data.count)
        if count > 0 { data.withUnsafeMutableBytes { process(sector, $0.baseAddress! + offset, count) } }
    }

    func process(_ sector: Int, _ data: UnsafeMutableRawPointer, _ count: Int) {
        let words = count / 8
        if mask.count < words { mask = [UInt64](repeating: 0, count: words) }
        var first: (UInt64, UInt64) = (UInt64(bitPattern: Int64(sector)).littleEndian, 0)
        withUnsafeMutableBytes(of: &first) { tweaks.process($0.baseAddress!, 16, $0.baseAddress!) }
        var low = UInt64(littleEndian: first.0)
        var high = UInt64(littleEndian: first.1)
        mask.withUnsafeMutableBufferPointer { mask in
            var i = 0
            while i < words {
                mask[i] = low.littleEndian
                mask[i + 1] = high.littleEndian
                let carry: UInt64 = high >> 63 == 1 ? 0x87 : 0
                high = high << 1 | low >> 63
                low = low << 1 ^ carry
                i += 2
            }
            func mix() {
                for i in 0..<words {
                    let at = data + i * 8
                    at.storeBytes(of: at.loadUnaligned(as: UInt64.self) ^ mask[i], as: UInt64.self)
                }
            }
            mix()
            blocks.process(data, count, data)
            mix()
        }
    }
}
