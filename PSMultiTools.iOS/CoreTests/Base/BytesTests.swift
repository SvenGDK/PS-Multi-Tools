import XCTest
@testable import Core

/// The shared functions for bytes, checksums and packed data. Everything else is built on them.
final class BytesTests: XCTestCase {
    func testReadsAndWritesNumbers() {
        let data: [UInt8] = [0xFE, 0x01, 0x82, 0x03, 0x84, 0x05, 0x86, 0xF7]
        XCTAssertEqual(data.u8(0), 0xFE)
        XCTAssertEqual(data.u16le(0), 0x01FE)
        XCTAssertEqual(data.u16be(0), 0xFE01)
        XCTAssertEqual(data.u32le(4), 0xF786_0584)
        XCTAssertEqual(data.u32be(4), 0x8405_86F7)
        XCTAssertEqual(data.i32le(4), 0xF786_0584 - (1 << 32))
        XCTAssertEqual(data.i32be(4), 0x8405_86F7 - (1 << 32))
        XCTAssertEqual(data.i64le(0), Int(bitPattern: 0xF786_0584_0382_01FE))
        XCTAssertEqual(data.i64be(0), Int(bitPattern: 0xFE01_8203_8405_86F7))
        var copy = bytes(8)
        copy.putI64le(0, data.i64le(0))
        XCTAssertEqual(copy, data)
        copy = bytes(8)
        copy.putI64be(0, data.i64be(0))
        XCTAssertEqual(copy, data)
        copy.putI32le(0, -2)
        copy.putI32be(4, -2)
        XCTAssertEqual(copy, [0xFE, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE])
        copy.putU16le(1, 0x12345)
        copy.putU16be(6, 0x6789)
        XCTAssertEqual(copy, [0xFE, 0x45, 0x23, 0xFF, 0xFF, 0xFF, 0x67, 0x89])
    }

    func testFindsAndCopiesParts() {
        var data = "abcabcd\0x".utf8Bytes
        XCTAssertEqual(data.indexOf("abcd".utf8Bytes), 3)
        XCTAssertEqual(data.indexOf("abc".utf8Bytes, from: 1), 3)
        XCTAssertEqual(data.indexOf("abcd".utf8Bytes, to: 6), -1)
        XCTAssertEqual(data.indexOf("zz".utf8Bytes), -1)
        XCTAssertEqual(data.zeroTerminated(3, 10), "abcd")
        XCTAssertEqual(data.zeroTerminated(3, 2), "ab")
        XCTAssertEqual(data.zeroTerminated(100, 2), "")
        XCTAssertTrue(data.hasAt(3, "abcd") && !data.hasAt(8, "xy") && !data.hasAt(-1, "a"))
        data.put(1, "XYZ".utf8Bytes, from: 1, count: 2)
        XCTAssertEqual(data.text(0, 4), "aYZa")
        XCTAssertEqual(data.part(1, 2), "YZ".utf8Bytes)
        XCTAssertEqual([UInt8]([0xE4, 0x41]).text(encoding: .isoLatin1), "äA")
        XCTAssertEqual([UInt8]([0xAB, 0x0C]).toHex(), "AB0C")
        XCTAssertEqual(parseHex("aB0c"), [0xAB, 0x0C])
        XCTAssertNil(parseHex("abc"))
        XCTAssertNil(parseHex("zz"))
        XCTAssertEqual(hex32(0x8099_0015), "0x80990015")
        XCTAssertEqual(hex32(-1), "0xFFFFFFFF")
        XCTAssertEqual("añ€".latin1, [0x61, 0xF1, 0x3F])
    }

    func testCalculatesChecksums() throws {
        let text = "123456789".utf8Bytes
        XCTAssertEqual(crc32(text), 0xCBF4_3926)
        XCTAssertEqual(crc32([]), 0)
        let crc = Crc32()
        crc.update(text, offset: 0, count: 4)
        crc.update(UnsafeRawBufferPointer(start: nil, count: 0))
        crc.update(text, offset: 4)
        XCTAssertEqual(crc.value, 0xCBF4_3926, "An empty piece changes nothing.")
        XCTAssertEqual(md5(text).toHex(), "25F9E794323B453885F5181F1B624D0B")
        XCTAssertEqual(sha1("123".utf8Bytes, "456789".utf8Bytes).toHex(), "F7C3BC1D808E04732ADF679965CCC34CA7AE3441")
        XCTAssertEqual(sha256(text).toHex(), "15E2B0D3C33891EBB0F1EF609EC419420C20E320CE94C65FBC8C3312448EB225")
        // Examples of FIPS 202 and RFC 4231.
        XCTAssertEqual(Sha3.hash([]).toHex(), "A7FFC6F8BF1ED76651C14756A061D662F580FF4DE43B49FA82D80A4B80F8434A")
        XCTAssertEqual(Sha3.hash("abc".utf8Bytes).toHex(), "3A985DA74FE225B2045C172D6BD390BD855F086E3E9D525B46BFE24511431532")
        XCTAssertEqual(Sha3.hash([UInt8](repeating: 0xA3, count: 200)).toHex(), "79F38ADEC5C20307A98EF76E8324AFBFD46CFD81B22E3973C65FA1BD9DE31787")
        XCTAssertEqual(hmacSha256("Jefe".utf8Bytes, "what do ya want for nothing?".utf8Bytes).toHex(), "5BDCC146BF60754E6A042426089575C75A003F089D2739839DEC58B964EC3843")
        let data = noise(1_000_003)
        let digest = Sha3()
        var at = 0
        for size in [1, 135, 136, 137, 999, 500_000, data.count] {
            let count = min(size, data.count - at)
            digest.update(data, offset: at, count: count)
            at += count
        }
        XCTAssertEqual(digest.digest(), Sha3.hash(data))
        let sums = try FileChecksums.of(MemorySource(text), Operation())
        XCTAssertEqual([sums.crc32Text, sums.md5], ["CBF43926", "25F9E794323B453885F5181F1B624D0B"])
    }

    func testEncryptsLikeTheStandard() {
        // Examples of NIST SP 800-38A.
        let key = parseHex("2B7E151628AED2A6ABF7158809CF4F3C")!
        let plain = parseHex("6BC1BEE22E409F96E93D7E117393172AAE2D8A571E03AC9C9EB76FAC45AF8E51")!
        XCTAssertEqual(AesEcb(key: key, decrypt: false).process(plain).toHex(), "3AD77BB40D7A3660A89ECAF32466EF97F5D3D58503B9699DE785895A96FDBAAF")
        let cbc = aesCbc(key, parseHex("000102030405060708090A0B0C0D0E0F")!, plain, false)
        XCTAssertEqual(cbc.toHex(), "7649ABAC8119B246CEE98E9B12E9197D5086CB9B507219EE95DB113A917678B2")
        XCTAssertEqual(aesCbc(key, parseHex("000102030405060708090A0B0C0D0E0F")!, cbc, true), plain)
        let counter = AesCtr(key: key, counter: parseHex("F0F1F2F3F4F5F6F7F8F9FAFBFCFDFEFF")!)
        var data = plain
        counter.process(0, &data)
        XCTAssertEqual(data.toHex(), "874D6191B620E3261BEF6864990DB6CE9806F66B7970FDFF8617187BB9FFFDFF")
        // Any part gives the same bytes.
        let long = noise(1000)
        var whole = long
        counter.process(0, &whole)
        for (start, count) in [(0, 1), (5, 20), (16, 16), (31, 900), (999, 1)] {
            var part = Array(long[start..<start + count])
            counter.process(start, &part)
            XCTAssertEqual(part, Array(whole[start..<start + count]))
        }
        // IEEE 1619, the first example.
        var sector = bytes(32)
        AesXts(dataKey: bytes(16), tweakKey: bytes(16), decrypt: false).process(0, &sector, 0, 32)
        XCTAssertEqual(sector.toHex(), "917CF69EBD68B2EC9B9FE9A3EADDA692CD43D2F59598ED858C02C2652FBF922E")
        AesXts(dataKey: bytes(16), tweakKey: bytes(16), decrypt: true).process(0, &sector, 0, 32)
        XCTAssertEqual(sector, bytes(32))
    }

    func testPacksAndUnpacks() throws {
        let data = Array(repeating: "Hello world ".utf8Bytes, count: 5000).flatMap { $0 } + noise(50_000)
        for raw in [false, true] {
            let packed = Zlib.pack(data, raw: raw)
            XCTAssertLessThan(packed.count, data.count)
            XCTAssertEqual(try Zlib.unpack(packed, size: data.count, raw: raw), data)
            assertThrows(EOFException.self) { try Zlib.unpack(packed, size: data.count + 1, raw: raw) }
            XCTAssertEqual(try InflaterInput(inputOf(packed), inflater: Inflater(raw: raw), size: 100).readAll(), data)
            assertThrows(EOFException.self) { try InflaterInput(inputOf(Array(packed.dropLast(100))), inflater: Inflater(raw: raw)).readAll() }
        }
        let output = ByteArrayOutput()
        let deflater = DeflaterOutput(output)
        for part in data.chunked(7777) { try deflater.write(part) }
        try deflater.finish()
        XCTAssertEqual(try Zlib.unpack(output.data, size: data.count), data)
        assertThrows(DataFormatException.self) { try Zlib.unpack(noise(100), size: 1000) }
        assertThrows(IOException.self) { try Zlib.gunzip([1, 2, 3]) }
    }

    func testReadsSources() throws {
        let data = noise(100_000)
        let parts = [MemorySource(Array(data[0..<10])), MemorySource([]), MemorySource(Array(data[10..<50_000])), MemorySource(Array(data[50_000...]))]
        let joined = JoinedSource(parts)
        XCTAssertEqual(joined.size, data.count)
        XCTAssertEqual(try joined.readAll(), data)
        XCTAssertEqual(try joined.readAt(5, 60_000), Array(data[5..<60_005]))
        XCTAssertEqual(try joined.slice(9, 3).readAll(), Array(data[9..<12]))
        assertThrows(EOFException.self) { try joined.readAt(99_999, 2) }
        assertThrows(EOFException.self) { try joined.slice(99_999, 2) }
        XCTAssertEqual(try joined.readUpTo(99_999, 2), [data[99_999]])
        XCTAssertEqual(try joined.readUpTo(100_000, 2), [])
        userMessage { try joined.readAll(maxSize: 10) }
        let input = joined.asInput(position: 99_990)
        XCTAssertEqual(try input.readUpTo(20), Array(data[99_990...]))
        XCTAssertEqual(try input.read(), -1)
        let buffered = BufferedInput(joined.asInput(), size: 100)
        XCTAssertEqual(try buffered.read(), Int(data[0]))
        XCTAssertEqual(try buffered.skip(9), 9)
        XCTAssertEqual(try buffered.readExactly(500), Array(data[10..<510]))
        XCTAssertEqual(try buffered.readAll(), Array(data[510...]))
        assertThrows(EOFException.self) { try buffered.readExactly(1) }
        let output = ByteArrayOutput()
        try joined.copyTo(output, Operation(), position: 3, count: 7)
        XCTAssertEqual(output.data, Array(data[3..<10]))
    }

    func testWritesFiles() throws {
        let path = try temporaryFolder().path + "/a.bin"
        let data = noise(1_000_000)
        let target = try FileTarget(path, writable: true)
        let output = TargetOutput(target, start: 5)
        try output.write(1)
        for part in data.chunked(12_345) { try output.write(part) }
        XCTAssertEqual(output.position, data.count + 6)
        try output.seek(0)
        try output.write("abcde")
        try output.flush()
        XCTAssertEqual(target.size, data.count + 6)
        XCTAssertEqual(try target.readAll(), "abcde".utf8Bytes + [1] + data)
        target.close()
        assertThrows(IOException.self) { try target.readAt(0, 1) }
        assertThrows(FileNotFoundException.self) { try FileTarget(path + "x") }
    }
}
