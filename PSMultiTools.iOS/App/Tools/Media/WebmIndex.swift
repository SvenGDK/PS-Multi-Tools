import Foundation

/// The parts of a WebM video: its beginning with the formats, and places where playing can start. Movies of games have up to several GB, so the page of the
/// player gets them piece by piece.
struct WebmIndex {
    /// A group of pictures that can be decoded without the ones before.
    struct Part {
        /// Time of the first picture in seconds.
        let time: Double
        let position: Int
    }

    /// The type with its codecs, for example `video/webm; codecs="vp9, opus"`.
    let type: String
    /// Length in seconds.
    let duration: Double
    /// Bytes in front of the first part.
    let headerSize: Int
    /// Bytes up to the end of the last part.
    let end: Int
    let parts: [Part]

    /// Nil for a file that has no list of its parts, or one that this reader does not understand.
    static func read(_ source: RandomSource) -> WebmIndex? { try? WebmReader(source).read() }
}

/// An element of the file: its number, and the place of its content.
private struct WebmElement {
    static let ebml = 0x1A45_DFA3, segment = 0x1853_8067, seekHead = 0x114D_9B74, seek = 0x4DBB, seekId = 0x53AB, seekPosition = 0x53AC
    static let info = 0x1549_A966, timeScale = 0x2AD7B1, duration = 0x4489
    static let tracks = 0x1654_AE6B, track = 0xAE, codec = 0x86
    static let cues = 0x1C53_BB6B, cuePoint = 0xBB, cueTime = 0xB3, cuePlace = 0xB7, cueCluster = 0xF1
    static let cluster = 0x1F43_B675

    let id: Int
    /// Position of the number.
    let start: Int
    /// Position of the content.
    let content: Int
    /// Nil when the file does not tell the size.
    let size: Int?
}

private struct WebmReader {
    private static let codecs = ["V_VP8": "vp8", "V_VP9": "vp9", "V_AV1": "av01.0.08M.08", "A_OPUS": "opus", "A_VORBIS": "vorbis"]
    /// More than any real list has. The limits end damaged files.
    private static let largestList = 32 << 20
    private static let mostElements = 1000

    private let source: RandomSource

    init(_ source: RandomSource) { self.source = source }

    func read() throws -> WebmIndex? {
        guard let head = try element(0, source.size), head.id == WebmElement.ebml, let size = head.size else { return nil }
        guard let segment = try element(head.content + size, source.size), segment.id == WebmElement.segment else { return nil }
        let base = segment.content
        let end = segment.size.map { min(base + $0, source.size) } ?? source.size
        var scale = 1_000_000, duration = 0.0, codecs: [String] = [], cues: WebmElement?, cuesPlace: Int?
        var position = base, count = 0, first: Int?
        while let next = try element(position, end), count < Self.mostElements {
            count += 1
            if next.id == WebmElement.cluster {
                first = next.start
                break
            }
            guard let size = next.size else { return nil }
            switch next.id {
            case WebmElement.info:
                let data = try content(next)
                for item in children(data) {
                    if item.id == WebmElement.timeScale { scale = number(data, item) }
                    if item.id == WebmElement.duration { duration = fraction(data, item) }
                }
            case WebmElement.tracks:
                let data = try content(next)
                for track in children(data) where track.id == WebmElement.track {
                    for item in children(data, track) where item.id == WebmElement.codec {
                        guard let name = Self.codecs[data.zeroTerminated(item.content, item.size ?? 0)] else { return nil }
                        if !codecs.contains(name) { codecs.append(name) }
                    }
                }
            case WebmElement.seekHead: cuesPlace = try cuesPlace ?? findCues(content(next)).map { base + $0 }
            case WebmElement.cues: cues = next
            default: break
            }
            position = next.content + size
        }
        guard let first, !codecs.isEmpty, duration > 0 else { return nil }
        if cues == nil, let cuesPlace { cues = try element(cuesPlace, source.size) }
        guard let cues, cues.id == WebmElement.cues else { return nil }
        let seconds = Double(scale) / 1_000_000_000
        var parts = partsOf(try content(cues), base, seconds, first..<end)
        if parts.isEmpty { return nil }
        // Without the beginning, the page would wait for it for ever.
        if parts[0].position > first { parts.insert(WebmIndex.Part(time: 0, position: first), at: 0) }
        // The list of the parts often stands behind the last one.
        let last = cues.start > first ? cues.start : end
        return WebmIndex(type: "video/webm; codecs=\"\(codecs.joined(separator: ", "))\"", duration: duration * seconds, headerSize: first, end: last, parts: parts)
    }

    /// Where the list of the parts begins, counted from the content of the segment.
    private func findCues(_ data: [UInt8]) -> Int? {
        for seek in children(data) where seek.id == WebmElement.seek {
            var id = 0, place: Int?
            for item in children(data, seek) {
                if item.id == WebmElement.seekId { id = number(data, item) }
                if item.id == WebmElement.seekPosition { place = number(data, item) }
            }
            if id == WebmElement.cues { return place }
        }
        return nil
    }

    private func partsOf(_ data: [UInt8], _ base: Int, _ seconds: Double, _ allowed: Range<Int>) -> [WebmIndex.Part] {
        var parts: [WebmIndex.Part] = []
        for point in children(data) where point.id == WebmElement.cuePoint {
            var time = 0, place: Int?
            for item in children(data, point) {
                if item.id == WebmElement.cueTime { time = number(data, item) }
                if item.id == WebmElement.cuePlace && place == nil { place = children(data, item).first { $0.id == WebmElement.cueCluster }.map { base + number(data, $0) } }
            }
            // Several pictures of one group can be in the list. Its first one counts.
            guard let place, allowed.contains(place), place > parts.last?.position ?? -1 else { continue }
            parts.append(WebmIndex.Part(time: Double(time) * seconds, position: place))
        }
        return parts
    }

    private func content(_ element: WebmElement) throws -> [UInt8] {
        guard let size = element.size, size <= Self.largestList else { throw EOFException() }
        return try source.readAt(element.content, size)
    }

    private func element(_ position: Int, _ end: Int) throws -> WebmElement? {
        if position < 0 || position >= end { return nil }
        return Self.element(try source.readUpTo(position, 12), 0, position)
    }

    /// The elements in a part of the file that is in memory.
    private func children(_ data: [UInt8], _ parent: WebmElement? = nil) -> [WebmElement] {
        var found: [WebmElement] = []
        var position = parent?.content ?? 0
        let end = parent.map { min(data.count, $0.content + ($0.size ?? data.count)) } ?? data.count
        while position < end, let next = Self.element(data, position, position), let size = next.size, size <= end - next.content {
            found.append(next)
            position = next.content + size
        }
        return found
    }

    /// Number and size have one to eight bytes. The zeros in front of the first bit that is set tell how many.
    private static func element(_ data: [UInt8], _ at: Int, _ position: Int) -> WebmElement? {
        guard at < data.count, data[at] != 0 else { return nil }
        let idLength = data[at].leadingZeroBitCount + 1
        guard idLength <= 4, at + idLength < data.count, data[at + idLength] != 0 else { return nil }
        let sizeAt = at + idLength, sizeLength = data[sizeAt].leadingZeroBitCount + 1
        guard sizeAt + sizeLength <= data.count else { return nil }
        let id = (at..<sizeAt).reduce(0) { $0 << 8 | Int(data[$1]) }
        let all = 1 << (7 * sizeLength) - 1
        let size = (sizeAt..<sizeAt + sizeLength).reduce(0) { $0 << 8 | Int(data[$1]) } & all
        return WebmElement(id: id, start: position, content: position + idLength + sizeLength, size: size == all ? nil : size)
    }

    private func number(_ data: [UInt8], _ element: WebmElement) -> Int { (element.content..<element.content + min(element.size ?? 0, 8)).reduce(0) { $0 << 8 | Int(data[$1]) } }

    private func fraction(_ data: [UInt8], _ element: WebmElement) -> Double {
        switch element.size {
        case 4: Double(Float(bitPattern: UInt32(data.u32be(element.content))))
        case 8: Double(bitPattern: UInt64(bitPattern: Int64(data.i64be(element.content))))
        default: 0
        }
    }
}
