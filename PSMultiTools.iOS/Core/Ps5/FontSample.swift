import Foundation

/// What a page needs to show a font file.
enum FontSample {
    /// Lines of sample text with their size, for a picture that is ``width`` wide. Lines of wide fonts have to be made smaller.
    static let lines: [(text: String, size: Int)] = [
        ("ABCDEFGHIJKLM", 72),
        ("NOPQRSTUVWXYZ", 72),
        ("abcdefghijklmnopqrstuvwxyz", 52),
        ("0123456789  .,;:!?  ()[]{}  +-*/=  @#$%&", 40),
        ("The quick brown fox jumps over the lazy dog", 40),
        ("ÄÖÜäöüß  ÀÉÈÊÇÑñ  ¿¡", 40),
    ]

    static let width = 1400

    private static let family = 1
    private static let windows = 3
    private static let macintosh = 1
    private static let english = 0x409

    /// The name of a TrueType or OpenType font.
    static func nameOf(_ file: StorageFile) throws -> String {
        guard let name = try use(file.open(), readName) else { throw UserException(t("This file is not a readable font.")) }
        return name
    }

    private static func readName(_ source: RandomSource) throws -> String? {
        var start = 0
        var header = try source.readUpTo(0, 16)
        if header.count == 16 && header.hasAt(0, "ttcf") {
            // A collection: the first font is shown.
            start = header.u32be(12)
            header = try source.readUpTo(start, 16)
        }
        guard header.count >= 6, header.u32be(0) == 0x0001_0000 || header.hasAt(0, "OTTO") || header.hasAt(0, "true") else { return nil }
        let list = try source.readUpTo(start + 12, header.u16be(4) * 16)
        guard let place = stride(from: 0, to: list.count / 16 * 16, by: 16).first(where: { list.hasAt($0, "name") }) else { return nil }
        let table = try source.readUpTo(list.u32be(place + 8), min(list.u32be(place + 12), 1 << 20))
        if table.count < 6 { return nil }
        let texts = table.u16be(4)
        var best: Int?
        var bestRank = -1
        for record in stride(from: 6, to: 6 + table.u16be(2) * 12, by: 12) {
            if record + 12 > table.count { return nil }
            if table.u16be(record + 6) != family { continue }
            let rank = (table.u16be(record) == windows ? 2 : 0) + (table.u16be(record + 4) == english ? 1 : 0)
            if rank > bestRank {
                best = record
                bestRank = rank
            }
        }
        guard let best else { return nil }
        let offset = texts + table.u16be(best + 10)
        let length = table.u16be(best + 8)
        if offset + length > table.count { return nil }
        if table.u16be(best) == macintosh { return table.text(offset, length, encoding: .isoLatin1) }
        return String(decoding: stride(from: offset, to: offset + length / 2 * 2, by: 2).map { UInt16(table.u16be($0)) }, as: UTF16.self)
    }
}
