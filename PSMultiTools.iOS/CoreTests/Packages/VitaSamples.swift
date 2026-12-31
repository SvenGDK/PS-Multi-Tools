import XCTest
import zlib
@testable import Core

/// Small packages for the PS Vita with noise as content. pkg2zip 2.6 extracted all of them to the same files as the class here, and the checksums in the test keep
/// them as they were then.
enum VitaSamples {
    static let game = "EP0001-PCSB00001_00-SAMPLEGAME000001"
    static let addOnId = "EP0001-PCSB00001_00-ADDCONT000000001"
    static let themeId = "EP0001-PCSB00009_00-SAMPLETHEME00001"
    static let mobileId = "EP0001-NPOA00001_00-0000000000000000"
    static let psp = "EP0001-ULES00001_00-SAMPLEDISC000001"
    static let ps1 = "EP0001-NPEE00001_00-SAMPLEPS1GAME001"

    /// The content of a disc: text, repeats and noise, so all forms of compressed blocks are in it.
    static let disc: [UInt8] = {
        var out = bytes(0x8000)
        out += String(repeating: "CD001 This is not a game. ", count: 2000).utf8Bytes
        out += TestData.noise(3, 70_000)
        let words = "a walk along the river bank with seven small dogs and one large cat".components(separatedBy: " ")
        var seed: UInt32 = 11
        while out.count < 300_000 {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            out += (words[Int(seed >> 24) % words.count] + (seed & 0x10000 == 0 ? " " : "\n")).utf8Bytes
        }
        for i in 0..<40_000 { out.append(UInt8(truncatingIfNeeded: i / 300)) }
        return out + bytes((2048 - out.count % 2048) % 2048)
    }()

    static func app() throws -> [UInt8] { try vita(0x15, 2, game, "gd") }

    static func update() throws -> [UInt8] { try vita(0x15, 3, game, "gp") }

    static func addOn() throws -> [UInt8] { try vita(0x16, 3, addOnId, "ac") }

    static func theme() throws -> [UInt8] { try vita(0x1F, 4, themeId, "th") }

    static func mobile() throws -> [UInt8] {
        let package = VitaPackageBuilder(0x18, 2, mobileId)
        package.folder("contents")
        package.folder("contents/Application")
        package.file("contents/Application/app.exe", TestData.noise(21, 5000))
        package.file("contents/Application/app.info", TestData.noise(22, 77))
        package.folder("contents/runtime")
        package.file("contents/runtime/keystone.bin", TestData.noise(23, 96))
        return package.build(nil)
    }

    static func pspGame() throws -> [UInt8] {
        let package = VitaPackageBuilder(0x07, 1, psp)
        package.file("PARAM.SFO", try sfo(("CATEGORY", "PP"), ("TITLE", "Sample: a disc?")))
        package.file("ICON0.PNG", TestData.noise(24, 900))
        package.folder("USRDIR")
        package.folder("USRDIR/CONTENT")
        package.file("USRDIR/CONTENT/EBOOT.PBP", try program(PspFileBuilder.discImage(disc, 16, psp), "ULES-00001"), isPspData: true)
        package.file("USRDIR/CONTENT/DOCUMENT.DAT", TestData.noise(25, 500), isPspData: true)
        package.file("USRDIR/CONTENT/PSP-KEY.EDAT", PspFileBuilder.edat(TestData.noise(26, 16)), isPspData: true)
        package.file("USRDIR/CONTENT/DLC/level.edat", PspFileBuilder.edat(TestData.noise(27, 1234)), isPspData: true)
        package.file("USRDIR/CONTENT/DLC/plain.bin", TestData.noise(28, 321), isPspData: true)
        return package.build(nil)
    }

    /// An update has its program under another name, and no disc.
    static func pspUpdate() throws -> [UInt8] {
        let package = VitaPackageBuilder(0x07, 1, psp)
        package.file("PARAM.SFO", try sfo(("CATEGORY", "PG"), ("TITLE", "Sample update")))
        package.file("USRDIR/CONTENT/PBOOT.PBP", try program(TestData.noise(29, 700), "ULES00001"), isPspData: true)
        return package.build(nil)
    }

    static func pspTheme() throws -> [UInt8] {
        let theme = "\0PTF\0\0\0\0Sample theme".utf8Bytes
        let package = VitaPackageBuilder(0x09, 1, psp)
        package.file("SAMPLE.PTF", PspFileBuilder.edat(theme + bytes(600 - theme.count)), isPspData: true)
        return package.build(nil)
    }

    static func ps1Game() throws -> [UInt8] {
        let package = VitaPackageBuilder(0x06, 1, ps1)
        package.file("PARAM.SFO", try sfo(("CATEGORY", "1P"), ("TITLE", "Sample PS1")))
        package.file("USRDIR/CONTENT/DOCUMENT.DAT", TestData.noise(31, 2000), isPspData: true)
        package.file("USRDIR/CONTENT/EBOOT.PBP", try program(PspFileBuilder.ps1Disc("PSISOIMG0000", 0x400), "SLES00001"), isPspData: true)
        package.file("USRDIR/CONTENT/texture.enc", TestData.noise(32, 640), isPspData: true)
        package.file("USRDIR/ISO.BIN.EDAT", TestData.noise(33, 100))
        return package.build(nil)
    }

    /// A license for a game, as text.
    static func license(_ contentId: String, _ size: Int = 512, dictionary: [UInt8]? = nil) -> String { pack(licenseData(contentId, size), dictionary: dictionary) }

    /// Content of a license. Real ones have many zeros, too.
    static func licenseData(_ contentId: String, _ size: Int = 512) -> [UInt8] {
        var data = TestData.noise(41, 300) + bytes(size - 300)
        data.put(size == 512 ? 0x10 : 0x50, contentId.utf8Bytes + bytes(0x30 - contentId.utf8.count))
        return data
    }

    static func pack(_ data: [UInt8], dictionary: [UInt8]? = nil) -> String {
        var stream = z_stream()
        deflateInit_(&stream, 9, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        defer { deflateEnd(&stream) }
        if let dictionary { deflateSetDictionary(&stream, dictionary, uInt(dictionary.count)) }
        var data = data
        var packed = bytes(4096)
        let size = data.withUnsafeMutableBufferPointer { input in
            packed.withUnsafeMutableBufferPointer { output in
                stream.next_in = input.baseAddress
                stream.avail_in = uInt(input.count)
                stream.next_out = output.baseAddress
                stream.avail_out = uInt(output.count)
                XCTAssertEqual(Z_STREAM_END, deflate(&stream, Z_FINISH))
                return output.count - Int(stream.avail_out)
            }
        }
        return Data(packed.prefix(size)).base64EncodedString()
    }

    static func sfo(_ values: (String, String)...) throws -> [UInt8] {
        let sfo = SfoFile()
        for (key, value) in values { try sfo.set(key, value) }
        return sfo.toBytes()
    }

    private static func vita(_ type: Int, _ key: Int, _ contentId: String, _ category: String) throws -> [UInt8] {
        let titleId = String(contentId.dropFirst(7).prefix(9))
        let sfo = try sfo(("APP_VER", "01.00"), ("CATEGORY", category), ("CONTENT_ID", contentId), ("TITLE", "Sample: Vita / game"), ("TITLE_ID", titleId))
        let package = VitaPackageBuilder(type, key, contentId)
        package.folder("sce_sys")
        package.folder("sce_sys/package")
        package.file("sce_sys/package/digs.bin", TestData.noise(5, 1000))
        package.file("sce_sys/param.sfo", sfo)
        package.file("sce_sys/icon0.png", TestData.noise(6, 3001))
        package.folder("data")
        package.folder("data/empty")
        package.file("data/\u{6E2C}\u{8A66} file.bin", TestData.noise(7, 70_001))
        package.file("data/nothing.bin", [])
        package.file("eboot.bin", TestData.noise(8, 40_000))
        return package.build(sfo)
    }

    static func program(_ disc: [UInt8], _ discId: String) throws -> [UInt8] {
        let parts = [try sfo(("DISC_ID", discId), ("TITLE", "Program")), TestData.noise(51, 333), [], [], TestData.noise(52, 50), [], TestData.noise(53, 1000), disc]
        var head = bytes(0x28)
        head.putI32be(0, 0x0050_4250)
        head.putI32le(4, 0x10000)
        var data: [UInt8] = []
        for (i, part) in parts.enumerated() {
            // The disc starts at a multiple of 16.
            if i == 7 { data += bytes((16 - (0x28 + data.count) % 16) % 16) }
            head.putI32le(8 + i * 4, 0x28 + data.count)
            data += part
        }
        return head + data
    }
}

/// Builds a PKG for PS Vita, PSP or PS1.
final class VitaPackageBuilder {
    private struct Item {
        let name: String
        let data: [UInt8]?
        let isPspData: Bool
    }

    private static let ps3Key = parseHex("2E7B71D7C9C9A14EA3221F188828B8F8")!
    private static let pspKey = parseHex("07F2C68290B50D2C33818D709B60E62B")!
    private static let vitaKeys = ["E31A70C9CE1DD72BF3C0622963F2ECCB", "423ACA3A2BD5649F9686ABAD6FD8801F", "AF07FD59652527BAF13389668B17D9EA"].map { parseHex($0)! }

    private let contentType: Int
    private let key: Int
    private let contentId: String
    private var items: [Item] = []

    init(_ contentType: Int, _ key: Int, _ contentId: String) {
        self.contentType = contentType
        self.key = key
        self.contentId = contentId
    }

    func folder(_ name: String) { items.append(Item(name: name, data: nil, isPspData: false)) }

    func file(_ name: String, _ data: [UInt8], isPspData: Bool = false) { items.append(Item(name: name, data: data, isPspData: isPspData)) }

    private func aligned(_ size: Int) -> Int { (size + 15) / 16 * 16 }

    private func number(_ value: Int) -> [UInt8] {
        var four = bytes(4)
        four.putI32be(0, value)
        return four
    }

    func build(_ sfo: [UInt8]?) -> [UInt8] {
        let tableSize = items.count * 32
        var place = tableSize
        var names: [Int] = []
        for item in items {
            names.append(place)
            place += aligned(item.name.utf8.count + 1)
        }
        let namesEnd = place
        var places: [Int] = []
        for item in items {
            places.append(place)
            place += aligned(item.data?.count ?? 0)
        }
        var data = bytes(place)
        /// The blocks that use the key of the PS3.
        var usesPs3Key = [Bool](repeating: false, count: place / 16)
        let counter = TestData.noise(99, 16)
        let main = key == 1 ? Self.pspKey : AesEcb(key: Self.vitaKeys[key - 2], decrypt: false).process(counter)
        for (i, item) in items.enumerated() {
            let row = i * 32
            let name = item.name.utf8Bytes
            let size = item.data?.count ?? 0
            data.putI32be(row, names[i])
            data.putI32be(row + 4, name.count)
            data.putI64be(row + 8, places[i])
            data.putI64be(row + 16, size)
            data[row + 24] = item.isPspData ? 0x90 : 0x80
            data[row + 27] = item.data == nil ? 4 : 3
            data.put(names[i], name)
            if let content = item.data { data.put(places[i], content) }
            // Every file of a package for the PSP can use the key of the PS3 or of the PSP.
            if key != 1 || item.isPspData { continue }
            for block in names[i] / 16..<(names[i] + aligned(name.count + 1)) / 16 { usesPs3Key[block] = true }
            for block in places[i] / 16..<(places[i] + aligned(size)) / 16 { usesPs3Key[block] = true }
        }
        var other = data
        AesCtr(key: main, counter: counter).process(0, &data)
        AesCtr(key: Self.ps3Key, counter: counter).process(0, &other)
        for block in usesPs3Key.indices where usesPs3Key[block] { data.put(block * 16, other, from: block * 16, count: 16) }

        var values = [(1, number(2)), (2, number(contentType)), (3, number(0)), (0x0D, number(0) + number(namesEnd) + bytes(32))]
        let valuesStart = 0x280
        let sfoStart = 0x400
        if let sfo { values.append((0x0E, number(sfoStart) + number(sfo.count) + number(0) + number(0x0360_0000) + bytes(40))) }
        let dataStart = 0x1000
        let tail = TestData.noise(77, 0x1E0) + bytes(0x20)
        var head = bytes(dataStart)
        head.putI32be(0, 0x7F50_4B47)
        head.putI32be(4, 0x8000_0002)
        head.putI32be(8, valuesStart)
        head.putI32be(12, values.count)
        head.putI32be(16, 0xC0)
        head.putI32be(20, items.count)
        head.putI64be(0x18, dataStart + data.count + tail.count)
        head.putI64be(0x20, dataStart)
        head.putI64be(0x28, data.count)
        head.put(0x30, contentId.utf8Bytes)
        head.put(0x60, TestData.noise(98, 16))
        head.put(0x70, counter)
        head.putI32be(0xC0, 0x7F65_7874)
        head.putI32be(0xE4, key == 1 ? 1 : 0xC000_0000 | key)
        var at = valuesStart
        for (id, value) in values {
            head.putI32be(at, id)
            head.putI32be(at + 4, value.count)
            head.put(at + 8, value)
            at += 8 + value.count
        }
        if let sfo { head.put(sfoStart, sfo) }
        return head + data + tail
    }
}

/// Builds the protected files of the PSP. It chooses the keys last, so everything in front of them can have any content.
enum PspFileBuilder {
    private static let key38 = parseHex("12468D7E1C42209BBA5426835EB03303")!
    private static let key63 = parseHex("9C9B1372F8C640CF1C62F5D592DDB582")!

    /// The key behind the signed bytes that makes the stream start as if signature and key were zeros.
    private static func keyFor(_ header: [UInt8], _ signed: Int, _ isImage: Bool) -> [UInt8] {
        let key = AesEcb(key: key38, decrypt: false).process(PspProtection.macOf(header, signed))
        return isImage ? AesEcb(key: key63, decrypt: false).process(key) : key
    }

    private static func stream(_ seed: [UInt8]) -> PspProtection.Stream { PspProtection.streamOf(bytes(16), AesEcb(key: key38, decrypt: false).process(bytes(16)), seed) }

    static func edat(_ content: [UInt8]) -> [UInt8] {
        var start = TestData.noise(61, 0x90)
        start[0x0C] = 0x90
        var header = TestData.noise(62, 0x90)
        header.put(0, "\0PGD".utf8Bytes)
        header.putI32le(4, 1)
        header.putI32le(8, 1)
        header.putI32le(0x44, content.count)
        header.putI32le(0x48, 0x400)
        header.putI32le(0x4C, 0x90)
        var data = content + bytes((16 - content.count % 16) % 16)
        stream(header.part(0x30, 16)).process(0, &data, 0, data.count)
        stream(header.part(0x10, 16)).process(0, &header, 0x30, 0x30)
        header.put(0x70, keyFor(header, 0x70, false))
        return start + header + data + bytes(16)
    }

    static func ps1Disc(_ magic: String, _ place: Int) -> [UInt8] {
        var data = TestData.noise(63, 0x2000)
        data.put(0, magic.utf8Bytes + bytes(16 - magic.utf8.count))
        data.put(place, "\0PGD".utf8Bytes)
        data.putI32le(place + 4, 1)
        data.putI32le(place + 8, 1)
        return data
    }

    /// A disc image with compressed blocks, stored ones, ones stored inside of the compression, and one without encryption.
    static func discImage(_ disc: [UInt8], _ sectorsPerBlock: Int, _ contentId: String) -> [UInt8] {
        let blockSize = sectorsPerBlock * 2048
        var header = TestData.noise(64, 0x100)
        header.put(0, "NPUMDIMG".utf8Bytes)
        header.putI32le(8, 0x0100_0001)
        header.putI32le(0x0C, sectorsPerBlock)
        header.put(0x10, contentId.utf8Bytes + bytes(0x30 - contentId.utf8.count))
        header.putI32le(0x54, 0)
        header.putI32le(0x64, disc.count / 2048 + 1)
        header.putI32le(0x6C, 0x100)
        let stream = stream(header.part(0xA0, 16))
        stream.process(0, &header, 0x40, 0x60)
        header.put(0xC0, keyFor(header, 0xC0, true))

        let count = (disc.count + blockSize - 1) / blockSize
        var table = TestData.noise(65, count * 32)
        var blocks: [UInt8] = []
        for i in 0..<count {
            let content = disc.part(i * blockSize, min(blockSize, disc.count - i * blockSize))
            let plain = content + bytes(blockSize - content.count)
            var data = LzrcEncoder().encode(plain)
            data += bytes((16 - data.count % 16) % 16)
            if data.count >= blockSize { data = plain }
            let place = 0x100 + table.count + blocks.count
            let isPlain = i % 5 == 1
            if !isPlain { stream.process(place / 16, &data, 0, data.count) }
            func number(_ k: Int) -> Int { table.u32le(i * 32 + k * 4) }
            table.putI32le(i * 32 + 16, place ^ number(2) ^ number(3))
            table.putI32le(i * 32 + 20, data.count ^ number(1) ^ number(2))
            table.putI32le(i * 32 + 24, (isPlain ? 4 : 0) ^ number(0) ^ number(3))
            blocks += data
        }
        return header + table + blocks
    }
}

/// Packs with LZRC. The tests need it, because nobody else has written a program that does it.
final class LzrcEncoder {
    private let shift: Int
    private var out: [UInt8] = []
    private var low = 0
    private var range = UInt32.max
    private var cache = -1
    private var waiting = 0
    private var literals = [UInt8](repeating: 0x80, count: 8 * 256)
    private var matches = [UInt8](repeating: 0x80, count: 8 * 8)
    private var lengths = [UInt8](repeating: 0x80, count: 8 * 31)
    private var distanceBits = [UInt8](repeating: 0x80, count: 9 * 39)
    private var distances = [UInt8](repeating: 0x80, count: 18 * 8)

    init(shift: Int = 5) { self.shift = shift }

    /// A block without compression.
    func store(_ data: [UInt8]) -> [UInt8] {
        var head: [UInt8] = [0x80, 0, 0, 0, 0]
        head.putI32be(1, data.count)
        return head + data
    }

    func encode(_ data: [UInt8]) -> [UInt8] {
        out.append(UInt8(shift))
        var latest: [Int: Int] = [:]
        var state = 0
        var position = 0
        var last = 0
        while position < data.count {
            // The last place with the same two bytes is good enough here.
            let place = position + 1 < data.count ? latest.updateValue(position, forKey: data.u16le(position)) : nil
            var length = 0
            if let place { while length < 255 && position + length < data.count && data[place + length] == data[position + length] { length += 1 } }
            let distance = position - (place ?? 0)
            let isUseful = length >= 2 && distance < 1 << 18 && (length > 3 || distance < 256)
            if !isUseful {
                bit(&matches, state * 8, 0)
                if state > 0 { state -= 1 }
                tree(&literals, (last >> shift & 7) * 256, 256 + data.u8(position), 8)
                last = data.u8(position)
                position += 1
                continue
            }
            bit(&matches, state * 8, 1)
            writeLength(length - 1, state, position)
            let lengthBits = bitsOf(length - 1)
            let bits = bitsOf(distance)
            if length - 1 > 2 { tree(&distanceBits, lengthBits * 39 + 7, 44 + bits, bitsOf(44 + bits)) } else { tree(&distanceBits, lengthBits * 39, 8 + bits, 3) }
            if bits > 0 { number(&distances, bits * 8, distance, bits) }
            position += length
            last = data.u8(position - 1)
            state = 6 + (position + 1) % 2
        }
        bit(&matches, state * 8, 1)
        writeLength(255, state, position)
        for _ in 0..<5 { moveOut() }
        return out
    }

    private func writeLength(_ length: Int, _ state: Int, _ position: Int) {
        let bits = bitsOf(length)
        for i in 0..<bits { bit(&matches, state * 8 + 1 + i, 1) }
        if bits < 7 { bit(&matches, state * 8 + 1 + bits, 0) }
        if bits > 0 { number(&lengths, state * 31 + (bits - 1) * 4 + (position << (bits - 1) & 3), length, bits) }
    }

    private func bitsOf(_ value: Int) -> Int { 63 - value.leadingZeroBitCount }

    private func tree(_ model: inout [UInt8], _ start: Int, _ value: Int, _ bits: Int) {
        for i in stride(from: bits - 1, through: 0, by: -1) { bit(&model, start + value >> (i + 1), value >> i & 1) }
    }

    private func number(_ model: inout [UInt8], _ start: Int, _ value: Int, _ bits: Int) {
        var left = bits
        func next() -> Int {
            left -= 1
            return value >> left & 1
        }
        if bits > 3 { for _ in 0..<min(bits - 3, 2) { bit(&model, start + 3, next()) } }
        if bits > 5 {
            refill()
            for _ in 0..<bits - 5 {
                range >>= 1
                if next() == 0 { low += Int(range) }
            }
        }
        for i in 0..<min(bits, 3) { bit(&model, start + i, next()) }
    }

    private func bit(_ model: inout [UInt8], _ index: Int, _ value: Int) {
        refill()
        let chance = UInt32(model[index])
        let bound = (range >> 8) * chance
        if value == 1 {
            range = bound
            model[index] = UInt8(chance - (chance >> 3) + 31)
        } else {
            low += Int(bound)
            range -= bound
            model[index] = UInt8(chance - (chance >> 3))
        }
    }

    private func refill() {
        if range >> 24 != 0 { return }
        moveOut()
        range <<= 8
    }

    /// Writes the highest byte as soon as no carry can change it anymore.
    private func moveOut() {
        if low < 0xFF00_0000 || low > 0xFFFF_FFFF {
            let carry = low >> 32
            if cache >= 0 { out.append(UInt8(truncatingIfNeeded: cache + carry)) }
            for _ in 0..<waiting { out.append(UInt8(truncatingIfNeeded: 0xFF + carry)) }
            waiting = 0
            cache = low >> 24 & 0xFF
        } else {
            waiting += 1
        }
        low = (low & 0x00FF_FFFF) << 8
    }
}
