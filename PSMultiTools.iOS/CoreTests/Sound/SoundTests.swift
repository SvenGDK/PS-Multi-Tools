import XCTest
@testable import Core

/// The expected values in sounds.txt come from the desktop version. The files have every way to store scale factors, band extensions and spectra.
final class SoundTests: XCTestCase {
    private let folder = MemoryTestFolder()

    private func resource(_ name: String) throws -> [UInt8] { try Expected.bytes("media/" + name) }

    private func file(_ name: String, _ data: [UInt8]) -> StorageFile { MemoryTestFile(name, data) }

    private func sound(_ name: String) throws -> StorageFile { file(name + ".at9", try resource(name + ".at9")) }

    private func rows() throws -> [[String]] { try Expected.text("media/sounds.txt").lines().filter { !$0.isEmpty }.map { $0.components(separatedBy: "|") } }

    /// The first half of the SHA-256, long enough to compare files.
    private func shortHash(_ data: [UInt8]) -> String { sha256(data).toHex(0, 16) }

    private func wave(_ file: StorageFile, _ format: WaveFormat = .pcm16) throws -> [UInt8] {
        try SoundConverter.toWave(file, folder, Operation(), format: format, name: "result.wav").readAll()
    }

    /// The samples of a WAV file with 16 bits.
    private func samples(_ wave: [UInt8], _ start: Int) -> [Int16] { stride(from: start, to: wave.count - 1, by: 2).map { Int16(truncatingIfNeeded: wave.u16le($0)) } }

    private func readAll(_ reader: PcmReader, _ step: Int) throws -> [Int16] {
        var values: [Int16] = []
        var buffer = [Int16](repeating: 0, count: step)
        while true {
            let count = try reader.read(&buffer)
            if count < 0 { return values }
            values += buffer[0..<count]
        }
    }

    func testDecodesEveryKindOfStreamLikeTheDesktopVersion() throws {
        let rows = try rows()
        XCTAssertEqual(rows.count, 13)
        for row in rows {
            let file = try sound(row[0])
            XCTAssertEqual(try SoundInfo.read(file).description, row[1], row[0])
            XCTAssertEqual(try SoundInfo.read(file).samples, Int(row[2]), row[0])
            XCTAssertEqual(shortHash(try wave(file, .pcm16)), row[3], "\(row[0]) 16-bit")
            XCTAssertEqual(shortHash(try wave(file, .pcm24)), row[4], "\(row[0]) 24-bit")
            XCTAssertEqual(shortHash(try wave(file, .float32)), row[5], "\(row[0]) float")
        }
    }

    func testReadsTheSameSamplesInPiecesOfAnySize() throws {
        for row in try rows() {
            let file = try sound(row[0])
            let expected = samples(try wave(file), try SoundInfo.read(file).loop == nil ? 44 : 112)
            for step in [1000, 4099, 65536] {
                try use(PcmReader.open(file)) { XCTAssertEqual(try readAll($0, step), expected, "\(row[0]) \(step)") }
            }
        }
    }

    func testContinuesAtAnySampleAfterAJump() throws {
        // The random noise of a band extension depends on everything before it, so a sound without extension is needed.
        let file = try sound("stereo")
        let expected = samples(try wave(file), 44)
        let reader = try PcmReader.open(file)
        defer { reader.close() }
        XCTAssertEqual(reader.channels, 2)
        var buffer = [Int16](repeating: 0, count: 3000)
        for start in [5000, 0, 767, 768, 769, 10, reader.length - 1500, 4096] {
            reader.seek(start)
            XCTAssertEqual(try reader.read(&buffer), 3000)
            XCTAssertEqual(buffer, Array(expected[start * 2..<start * 2 + 3000]), "\(start)")
            XCTAssertEqual(reader.position, start + 1500)
        }
        reader.seek(reader.length + 5)
        XCTAssertEqual(try reader.read(&buffer), -1)
        reader.seek(reader.length - 1)
        XCTAssertEqual(try reader.read(&buffer), 2)
        reader.seek(-5)
        XCTAssertEqual(reader.position, 0)
        XCTAssertEqual(try reader.read(&buffer, offset: 0, count: 1), 0)
    }

    func testRepeatsTheLoopOfTheFile() throws {
        let file = try sound("mono")
        XCTAssertEqual(try SoundInfo.read(file).loop, SampleRange(first: 1000, last: 3999))
        let expected = samples(try wave(file), 112)
        let reader = try PcmReader.open(file)
        defer { reader.close() }
        reader.loop = reader.info.loop
        var buffer = [Int16](repeating: 0, count: 20_000)
        XCTAssertEqual(try reader.read(&buffer), 20_000)
        XCTAssertEqual(buffer, buffer.indices.map { expected[$0 < 4000 ? $0 : 1000 + ($0 - 1000) % 3000] })
        reader.loop = nil
        XCTAssertLessThan(try readAll(reader, 512).count, expected.count)
        reader.loop = SampleRange(first: 10, last: reader.length)
        XCTAssertNil(reader.loop)
    }

    func testPlaysWavFilesWithAllSampleFormats() throws {
        let file = try sound("stereo")
        let expected = samples(try wave(file), 44)
        for (format, codec) in [(WaveFormat.pcm16, "16-bit PCM"), (.pcm24, "24-bit PCM"), (.float32, "32-bit float")] {
            let wave = try Atrac9File.open(file).saveWave(folder, "\(format).wav", format, Operation())
            let info = try SoundInfo.read(wave)
            XCTAssertEqual(info.codec, codec)
            XCTAssertEqual(info.samples, expected.count / 2)
            let actual = try use(PcmReader.open(wave)) { try readAll($0, 4096) }
            XCTAssertEqual(actual.count, expected.count)
            let difference = zip(expected, actual).map { abs(Int($0) - Int($1)) }.max() ?? 0
            XCTAssertLessThanOrEqual(difference, format == .pcm16 ? 0 : 1, "\(format)")
        }
        // Eight bits have no sign.
        var header = try XCTUnwrap(folder.fileAt("pcm16.wav")).readAll().part(0, 44)
        header.putI32le(4, 40)
        header.putI32le(20, 0x0001_0001)
        header.putI32le(32, 0x0008_0001)
        header.putI32le(40, 4)
        XCTAssertEqual(try use(PcmReader.open(self.file("a.wav", header + [0, 127, 128, 255]))) { try readAll($0, 9) }, [-32768, -256, 0, 32512])
        header.putI32le(20, 0x0001_0006)
        let other = self.file("a.wav", header + [0, 127, 128, 255])
        XCTAssertEqual(try SoundInfo.read(other).description, "Format 0006, 1 channel, 48000 Hz, 0:00")
        XCTAssertEqual(userMessage { try PcmReader.open(other) }, "a.wav could not be played.")
    }

    /// Fractions with 32 and 64 bits that are too loud or no numbers at all.
    func testPlaysFractionsOutOfRange() throws {
        let values = [0, 0.5, -0.5, 1, -1, 7, -7, .infinity, -.infinity, .nan]
        let expected: [Int16] = [0, 16384, -16384, 32767, -32768, 32767, -32768, 32767, -32768, 0]
        for bits in [32, 64] {
            var data: [UInt8] = []
            for value in values {
                data += bytes(8)
                if bits == 32 { data.putI32le(data.count - 8, Int(Float(value).bitPattern)) } else { data.putI64le(data.count - 8, Int(Int64(bitPattern: value.bitPattern))) }
                data.removeLast(8 - bits / 8)
            }
            var header = "RIFF".latin1 + bytes(4) + "WAVEfmt ".latin1 + bytes(20) + "data".latin1 + bytes(4)
            header.putI32le(16, 16)
            header.putI32le(20, 0x0001_0003)
            header.putI32le(24, 48000)
            header.putI32le(28, 48000 * bits / 8)
            header.putI32le(32, bits / 8 | bits << 16)
            header.putI32le(40, data.count)
            XCTAssertEqual(try use(PcmReader.open(file("a.wav", header + data))) { try readAll($0, 4) }, expected, "\(bits)")
        }
    }

    func testDescribesTheLengthInMinutes() {
        let info = SoundInfo(codec: "ATRAC9", channels: 2, sampleRate: 48000, bits: 0, samples: 48000 * 84, loop: SampleRange(first: 48000 * 3, last: 48000 * 80 - 1))
        XCTAssertEqual(info.description, "ATRAC9, 2 channels, 48000 Hz, 1:24, loop from 0:03 to 1:20")
        XCTAssertEqual(info.duration, 84_000)
        XCTAssertEqual(SoundConverter.waveName("sound.at9"), "sound.wav")
        XCTAssertEqual(WaveFormat.allCases.map(\.label), ["16-bit", "24-bit", "32-bit float"])
    }

    func testWritesTheFormatOfTheNewFileIntoTheLog() throws {
        var lines: [String] = []
        let result = try SoundConverter.toWave(sound("mono"), folder, Operation { lines.append($0) })
        XCTAssertEqual(result.name, "mono.wav")
        XCTAssertEqual(lines, ["mono.wav: 16-bit PCM, 1 channel, 48000 Hz, 0:00, loop from 0:00 to 0:00"])
    }

    func testRefusesFilesWithoutSound() throws {
        XCTAssertEqual(userMessage { try Atrac9File.open(file("a.at9", bytes(100))) }, "a.at9 is not a WAV or AT9 file.")
        let data = try wave(sound("stereo"))
        XCTAssertEqual(userMessage { try Atrac9File.open(file("a.wav", data)) }, "a.wav is not an AT9 file.")
        XCTAssertEqual(userMessage { try SoundInfo.read(file("a.wav", data.part(0, 36))) }, "a.wav has no sound data.")
        // A stream that is cut off has only the superframes that are complete.
        let stream = try resource("stereo.at9")
        let short = try wave(file("a.at9", stream.part(0, stream.count / 2)))
        XCTAssertGreaterThan(short.count, 44)
        XCTAssertEqual(short.part(44, short.count - 44), data.part(44, short.count - 44))
        // Zeros after the header must not take long.
        let begin = uptime
        XCTAssertEqual(userMessage { try SoundInfo.read(file("a.wav", data.part(0, 12) + bytes(1 << 24))) }, "a.wav has no sound data.")
        XCTAssertLessThan(uptime - begin, 5000)
    }

    /// Runs a reader on changed and cut copies of a file. Only errors for the user may come out.
    private func checkDamaged(_ data: [UInt8], _ rounds: Int, _ read: ([UInt8]) throws -> Void) {
        var random = JavaRandom(1)
        for round in 0..<rounds {
            var copy = data
            if round % 3 == 0 {
                copy.removeLast(data.count - random.nextInt(data.count + 1))
            } else {
                // Damage near the start hits the tables, damage elsewhere the content.
                let limit = round % 3 == 1 ? min(data.count, 512) : data.count
                for _ in 0..<1 + random.nextInt(8) {
                    let place = random.nextInt(limit)
                    copy[place] = random.nextInt(3) == 0 ? 0xFF : UInt8(truncatingIfNeeded: random.nextInt())
                }
            }
            do {
                try read(copy)
            } catch {
                XCTAssertTrue(error is UserException || error is EOFException, "Round \(round) ends with \(error)")
            }
        }
    }

    func testAnswersDamagedSoundsWithAnError() throws {
        for name in ["mono", "stereo-extension", "surround-7", "high-rate", "low-rate"] {
            let data = try resource(name + ".at9")
            checkDamaged(data, 600) { _ = try wave(file("a.at9", $0)) }
            checkDamaged(data, 150) { data in try use(PcmReader.open(MemorySource(data), "a.at9")) { _ = try readAll($0, 5000) } }
        }
        var damaged = try resource("stereo.at9")
        for i in damaged.count / 2..<damaged.count { damaged[i] = 0xFF }
        let target = MemoryTestFolder()
        XCTAssertEqual(userMessage { try SoundConverter.toWave(file("a.at9", damaged), target, Operation()) }, "a.at9 is damaged and cannot be decoded.")
        XCTAssertTrue(target.entries.isEmpty)
    }

    /// Changes only the packed frames, so the decoder sees much more nonsense than with a damaged file.
    func testSurvivesNonsenseInTheFrames() throws {
        for row in try rows() {
            var data = try resource(row[0] + ".at9")
            let start = data.indexOf("data".latin1) + 8
            for seed in 1...40 {
                let content = noise(data.count - start, seed: UInt64(seed))
                // The first bits of each superframe have to be right, or the decoder stops there at once.
                for i in stride(from: start, to: data.count, by: seed % 7 + 1) where i % 4 != 0 { data[i] = content[i - start] }
                do {
                    try use(PcmReader.open(MemorySource(data), "a.at9")) { _ = try readAll($0, 5000) }
                } catch {
                    XCTAssertTrue(error is UserException, "\(error)")
                }
            }
        }
    }

    /// One superframe with a mono channel. All units have the highest scale factor, so only the gradient decides about their bits.
    private func loudStream(gradient: Int) -> [UInt8] {
        var bits: [Bool] = []

        func put(_ value: Int, _ count: Int) { for i in 0..<count { bits.append(value >> (count - 1 - i) & 1 == 1) } }

        // The first frame with its own bands: 3 bands with 10 units, no extension.
        put(0, 2)
        put(0, 4)
        put(0, 1)
        // The gradient has the same value everywhere.
        put(0, 2)
        put(1, 6)
        put(0, 6)
        put(gradient, 5)
        put(gradient, 5)
        put(0, 4)
        put(0, 1)
        // Scale factors with five bits.
        put(1, 2)
        put(3, 2)
        for _ in 0..<10 { put(31, 5) }
        let content = noise(24 * 4)
        for byte in content { put(Int(byte), 8) }
        let size = 128
        bits += [Bool](repeating: false, count: size * 8 - bits.count)
        let data = stride(from: 0, to: bits.count, by: 8).map { start in (0..<8).reduce(UInt8(0)) { $0 << 1 | (bits[start + $1] ? 1 : 0) } }

        var format = bytes(52)
        format.putU16le(0, 0xFFFE)
        format.putU16le(2, 1)
        format.putI32le(4, 48000)
        format.putI32le(24, 0x47E1_42D2)
        format.putI32be(44, 0xFE << 24 | 7 << 20 | (size - 1) << 5)
        var fact = bytes(12)
        fact.putI32le(0, 256)
        var stream = "RIFF".latin1 + bytes(4) + "WAVE".latin1
        for (name, part) in [("fmt ", format), ("fact", fact), ("data", data)] {
            stream += name.latin1 + bytes(4) + part
            stream.putI32le(stream.count - part.count - 4, part.count)
        }
        return stream
    }

    /// Units have at most 30 bits. Vibration sounds of PS5 games would get more without this limit, and their numbers would be read from the wrong places.
    func testDecodesUnitsWithTheMostBits() throws {
        let limited = try wave(file("a.at9", loudStream(gradient: 0)), .float32)
        XCTAssertEqual(limited.count, 44 + 256 * 4)
        XCTAssertGreaterThan(samples(limited, 44).filter { $0 != 0 }.count, 256)
        XCTAssertEqual(limited, try wave(file("a.at9", loudStream(gradient: 1)), .float32))
        XCTAssertNotEqual(limited, try wave(file("a.at9", loudStream(gradient: 2)), .float32))
    }

    func testStopsWhenTheJobIsCancelled() throws {
        let target = MemoryTestFolder()
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try SoundConverter.toWave(sound("stereo"), target, operation) }
        XCTAssertTrue(target.entries.isEmpty)
    }

    /// Playing needs a small part of the time that a sound takes, so the battery lasts. The limit is for stereo, other sounds take more or less time by their channels.
    func testDecodesMuchFasterThanPlaying() throws {
        for name in ["stereo", "stereo-extension", "surround-7"] {
            let data = try resource(name + ".at9")
            let info = try RiffFile.read(MemorySource(data), name)
            let reader = try PcmReader.open(MemorySource(data), name)
            var buffer = [Int16](repeating: 0, count: 8192)
            // The time of the processor for this thread, so other programs do not count.
            let begin = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            var samples = 0
            for _ in 0..<200 {
                reader.seek(0)
                while case let count = try reader.read(&buffer), count > 0 { samples += count / reader.channels }
            }
            let seconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - begin) / 1e9
            let factor = Double(samples) / Double(reader.sampleRate) / seconds
            print("## ATRAC9 \(name): \(Int(factor)) times faster than playing, \(info.dataSize) bytes")
            XCTAssertGreaterThan(factor * Double(reader.channels) / 2, 50)
        }
    }
}
