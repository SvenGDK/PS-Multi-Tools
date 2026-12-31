import XCTest
@testable import Core

/// Only for a run by hand, with images of real discs. The images are only read. New files go into the folder PSMT_WORK.
final class RealDiscsTests: XCTestCase {
    private let values = ProcessInfo.processInfo.environment

    private func value(_ name: String) throws -> String {
        guard let value = values[name], !value.isEmpty else { throw XCTSkip("\(name) is not set.") }
        return value
    }

    private func work() throws -> DiskFolder { try DiskFolder(value("PSMT_WORK")) }

    /// The time of a clock, of the calling thread and of all threads together. The last two do not depend on other programs that run at the same time.
    private struct Time: CustomStringConvertible {
        var total = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
        var thread = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9
        var process = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9

        func since(_ start: Time) -> Time { Time(total: total - start.total, thread: thread - start.thread, process: process - start.process) }

        var description: String { String(format: "%.2f s (%.2f s on this thread, %.2f s on all)", total, thread, process) }
    }

    private func seconds<R>(_ block: () throws -> R) rethrows -> (result: R, time: Time) {
        let start = Time()
        let result = try block()
        return (result, Time().since(start))
    }

    private func speed(_ bytes: Int, _ time: Time) -> String { String(format: "%.0f MB/s, ", Double(bytes) / 1e6 / time.total) + "\(time)" }

    /// Reads the files of all images in the folders of PSMT_DISCS, separated by colons.
    func testReadsTheFilesOfRealDiscs() throws {
        for path in try value("PSMT_DISCS").components(separatedBy: ":") {
            let near = Neighbours(folder: DiskFolder(path))
            for file in try near.files() where [".iso", ".cue", ".vcd", ".cso", ".zso", ".dax", ".img", ".mdf"].contains(FileNames.ending(file.name)) {
                do {
                    let (text, time) = try seconds {
                        let disc = try DiscImage.open(file, near: near)
                        defer { disc.close() }
                        let entries = try disc.files(recursive: true)
                        // The start of every file has to be in the image. A cut image has fewer sectors than its table says.
                        let missing = entries.filter { !$0.isFolder && $0.size > 0 && (try? $0.readFrom(disc.data, 1)) == nil }
                        let id = try DiscIds.read(disc) ?? "no id"
                        let size = ByteSize.format(entries.reduce(0) { $0 + $1.size })
                        return "\(disc.format) [\(disc.volumeLabel)] \(entries.count) entries, \(missing.count) missing, \(size), \(id)"
                    }
                    print("\(file.name): \(text), \(time)")
                } catch {
                    print("\(file.name): ! \(describe(error))")
                }
            }
        }
    }

    /// Packs and unpacks the image PSMT_IMAGE in all formats and measures the speed.
    func testPacksRealImages() throws {
        let image = DiskFile(try value("PSMT_IMAGE"))
        let folder = try work()
        let size = image.size
        let expected = try DiscSamples.sha1(image.open())
        for (format, level, blockSize) in [(CompressedIsoFormat.cso, 7, 2048), (.cso, 9, 2048), (.cso, 7, 65536), (.zso, 7, 2048), (.zso, 7, 65536), (.cso2, 5, 4096)] {
            let (packed, packing) = try seconds {
                try CompressedIso.compress(image, folder, "packed" + format.ending, Operation(), format: format, level: level, blockSize: blockSize)
            }
            print("\(format), level \(level), blocks of \(blockSize): \(packed.size * 100 / size) %, packing \(speed(size, packing))")
            for _ in 0..<3 {
                let (unpacked, unpacking) = try seconds { try CompressedIso.decompress(packed, folder, "unpacked.iso", Operation()) }
                print("  unpacking \(speed(size, unpacking))")
                XCTAssertEqual(try DiscSamples.sha1(unpacked.open()), expected)
            }
            let (_, reading) = try seconds { XCTAssertEqual(try DiscSamples.sha1(CompressedIsoSource(source: packed.open())), expected) }
            print("  reading on one thread with checksum \(speed(size, reading))")
            try packed.delete()
        }
        try folder.remove("unpacked.iso")
    }

    /// Merges the files of the sheet PSMT_SHEET, compares the result with "Name_merged.cue" next to it when it exists, and splits it again.
    func testMergesAndSplitsRealDumps() throws {
        let file = DiskFile(try value("PSMT_SHEET"))
        let folder = try work()
        let source = DiskFolder(file.path.substringBeforeLast("/"))
        let sheet = try CueSheet.load(file, near: Neighbours(folder: source))
        let name = FileNames.stem(file.name) + "_merged"
        let (merged, time) = try seconds { try BinMerger.merge(sheet, folder, name + ".cue", Operation()) }
        print("\(sheet.tracks.count) tracks, \(Msf.format(sheet.sectorCount)), merging \(speed(merged.bins[0].size, time))")
        if let other = try source.fileAt(name + ".bin"), let otherSheet = try source.fileAt(name + ".cue") {
            XCTAssertEqual(try DiscSamples.sha1(merged.bins[0].open()), try DiscSamples.sha1(other.open()))
            XCTAssertEqual(try DiscSamples.text(merged.cue).lines(), try DiscSamples.text(otherSheet).lines())
            print("same as \(other.name)")
        }
        let parts = try BinMerger.split(CueSheet.load(merged.cue, near: Neighbours(folder: folder)), folder, file.name, Operation(), subfolder: "tracks")
        XCTAssertEqual(parts.bins.map(\.name), sheet.files.map(\.name))
        for (own, other) in zip(parts.bins, sheet.files) { XCTAssertEqual(try DiscSamples.sha1(own.open()), try DiscSamples.sha1(other.open()), own.name) }
        XCTAssertEqual(try DiscSamples.text(parts.cue).trim().lines(), try DiscSamples.text(file).trim().lines())
        for file in merged.bins + [merged.cue] { try file.delete() }
        try folder.folder("tracks").delete()
    }

    /// Converts the sheet PSMT_SHEET for POPS and back. PSMT_VCD can name the file that another program has made of it. Only their headers are compared.
    func testConvertsRealDumpsForPops() throws {
        let file = DiskFile(try value("PSMT_SHEET"))
        let folder = try work()
        let near = Neighbours(folder: DiskFolder(file.path.substringBeforeLast("/")))
        let sheet = try CueSheet.load(file, near: near)
        let (vcd, time) = try seconds { try PopsImage.create(sheet, folder, "game.VCD", PopsOptions(), Operation { print($0) }) }
        print("converting \(speed(vcd.size, time))")
        if let path = values["PSMT_VCD"], !path.isEmpty {
            func header(_ file: StorageFile) throws -> [UInt8] { try use(file.open()) { try $0.readAt(0, DiscImage.popsHeaderSize) } }
            let own = try header(vcd)
            let other = try header(DiskFile(path))
            XCTAssertEqual(own.indices.filter { own[$0] != other[$0] }, [])
            print("header compared with \(path)")
        }
        let disc = try DiscImage.open(vcd)
        XCTAssertEqual(try DiscIds.read(disc), try DiscIds.find(file, near: near))
        disc.close()
        let back = try PopsImage.extract(vcd, folder, "game.cue", Operation())
        XCTAssertEqual(try DiscSamples.sha1(back.bins[0].open()), try DiscSamples.sha1(sheet.files.openJoined()))
        print(try DiscSamples.text(back.cue))
        let changes = PopsOptions(gapSeconds: 2, patchVideoMode: true, enableCheats: true)
        let (_, patching) = try seconds { try PopsImage.create(sheet, folder, "game.VCD", changes, Operation { print($0) }) }
        print("converting with changes \(speed(vcd.size, patching))")
        for file in back.bins + [back.cue, vcd] { try file.delete() }
    }
}
