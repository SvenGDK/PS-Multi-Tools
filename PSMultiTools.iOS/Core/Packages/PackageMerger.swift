import Foundation

/// The parts of one split package, in the order they belong together.
final class PackageSet: CustomStringConvertible {
    /// Common part of the file names, for example "UP0000-PPSA00000_00-NAME000000000000".
    let name: String
    let parts: [StorageFile]
    /// Size of all parts together.
    let size: Int
    /// Why the parts cannot be merged, or nil.
    let problem: String?

    init(name: String, parts: [StorageFile], size: Int, problem: String?) {
        self.name = name
        self.parts = parts
        self.size = size
        self.problem = problem
    }

    var outputName: String { name + "-merged.pkg" }

    var description: String { name }

    fileprivate func requireComplete() throws {
        if let problem { throw UserException(Texts.titled(name, problem)) }
    }

    /// All parts as one package, for example for ``PackageSummary`` or for a console that installs it. Nothing is copied.
    func open() throws -> RandomSource {
        try requireComplete()
        var sources: [RandomSource] = []
        do {
            for part in parts { sources.append(try part.open()) }
        } catch {
            sources.forEach { $0.close() }
            throw error
        }
        return JoinedSource(sources)
    }
}

/// What ``PackageMerger`` has found.
struct PackageSets {
    let sets: [PackageSet]
    /// Names of the packages that are complete already and of other files.
    let skipped: [String]
}

/// Joins split packages of PS4 and PS5: "name_0.pkg", "name_1.pkg" ... and the last part "name_sc.pkg". When a package has only two files, the first one is
/// "name.pkg".
enum PackageMerger {
    private struct Part {
        let name: String
        let number: Int
        let file: StorageFile
    }

    private static let partName = Pattern("^(.+)_([0-9]{1,4}|sc)\\.pkg$", ignoreCase: true)
    private static let last = Int.max
    private static let container = 0x7F43_4E54
    private static let image = 0x7F46_4948

    /// Finds all split packages in a folder.
    static func find(_ folder: StorageFolder, onlyName: String? = nil) throws -> PackageSets {
        try find(folder.list().compactMap { $0 as? StorageFile }, onlyName: onlyName)
    }

    /// Finds all split packages in a list of files and puts their parts into the right order. Files without the ending ".pkg" are left out.
    static func find(_ files: [StorageFile], onlyName: String? = nil) throws -> PackageSets {
        var parts: [Part] = []
        var skipped: [String] = []
        let packages = files.filter { $0.name.hasSuffixIgnoreCase(".pkg") }.sortedBy { $0.name.lowercased() }
        // Only a file with a last part next to it can be the first one of two.
        let withLast = Set(packages.compactMap(partOf).filter { $0.number == last }.map { $0.name.lowercased() })
        for file in packages where !file.name.hasSuffixIgnoreCase("-merged.pkg") {
            let stem = FileNames.stem(file.name)
            if let part = partOf(file) {
                parts.append(part)
            } else if withLast.contains(stem.lowercased()) && !pairOf(file, packages).isEmpty {
                parts.append(Part(name: stem, number: 0, file: file))
            } else {
                skipped.append(file.name)
            }
        }
        let sets = try parts.groupedBy { $0.name.lowercased() }.map(\.values).filter { onlyName == nil || $0[0].name.equalsIgnoreCase(onlyName) }
            .map { try check($0[0].name, $0.sortedBy(\.number)) }
        return PackageSets(sets: sets, skipped: skipped)
    }

    /// The split package that a file belongs to. Nil when the file is no part or the only one. The list has to contain the file itself.
    static func findWith(_ part: StorageFile, _ files: [StorageFile]) throws -> PackageSet? {
        let name = partOf(part)?.name ?? FileNames.stem(part.name)
        return try find(files, onlyName: name).sets.first { set in set.parts.count > 1 && set.parts.contains { $0.name.equalsIgnoreCase(part.name) } }
    }

    /// True when a file has the name of a part, such as "name_0.pkg" or "name_sc.pkg".
    static func isPart(_ name: String) -> Bool { partName.matches(name) }

    /// "name.pkg" and "name_sc.pkg" when they are the only two files of a package. Empty when `file` is none of them.
    /// - Parameter files: All files of the folder.
    static func pairOf(_ file: StorageFile, _ files: [StorageFile]) -> [StorageFile] {
        let part = partOf(file)
        if let part, part.number != last { return [] }
        let name = part?.name ?? FileNames.stem(file.name)
        let parts = files.filter { $0.name.hasPrefixIgnoreCase(name) }.compactMap(partOf).filter { $0.name.equalsIgnoreCase(name) }
        // With numbered parts the file without a number is another package.
        guard let end = parts.first, parts.allSatisfy({ $0.number == last }) else { return [] }
        guard let first = files.first(where: { $0.name.equalsIgnoreCase(name + ".pkg") }), isFirstOfTwo(first) else { return [] }
        return [first, end.file]
    }

    /// True for a file such as "name.pkg" that only is the start of a package. Its header names a place behind its own end, where "name_sc.pkg" follows.
    static func isFirstOfTwo(_ file: StorageFile) -> Bool {
        if isPart(file.name) { return false }
        // A file that cannot be read may be a download that is still running.
        let isStart = try? use(file.open()) { source in
            let header = try source.readUpTo(0, 0x60)
            return header.count == 0x60 && header.u32be(0) == image && known(header.i64le(0x58)) >= source.size
        }
        return isStart ?? false
    }

    /// Writes "name-merged.pkg". The parts are not changed.
    static func merge(_ set: PackageSet, _ target: StorageFolder, _ operation: Operation) throws -> StorageFile {
        try set.requireComplete()
        try target.requireSpace(set.size)
        return try target.write(set.outputName) { output in
            for (i, part) in set.parts.enumerated() {
                operation.log(t("Adding {0}", part.name))
                let status = t("Merging part {0} of {1}", i + 1, set.parts.count)
                try use(part.open()) { try $0.copyTo(output, operation, doneBefore: output.position, total: set.size, status: status) }
            }
            if output.position != set.size { throw UserException(t("A part changed its size while it was being merged. Start again when all downloads are finished.")) }
        }
    }

    private static func partOf(_ file: StorageFile) -> Part? { partName.matchEntire(file.name).map { Part(name: $0[1], number: $0[2].toInt() ?? last, file: file) } }

    private static func check(_ name: String, _ parts: [Part]) throws -> PackageSet {
        let size = parts.reduce(0) { $0 + $1.file.size }
        var problem: String?
        do {
            problem = try findProblem(parts, size)
        } catch let error where error is UserException || error is IOException {
            // Parts that cannot be read are a problem of this package. The others in the folder do not need them.
            problem = describe(error)
        }
        return PackageSet(name: name, parts: parts.map(\.file), size: size, problem: problem)
    }

    private static func findProblem(_ parts: [Part], _ size: Int) throws -> String? {
        func fileName(_ number: Int) -> String { "\(parts[0].name)_\(number).pkg" }
        if parts[0].number != 0 { return t("The first part {0} is missing.", fileName(0)) }
        for i in 1..<max(1, parts.count) {
            let number = parts[i].number
            if number == last { break }
            if number == parts[i - 1].number { return t("Part {0} exists twice.", number) }
            if number != i { return t("Part {0} is missing.", fileName(i)) }
        }
        if parts.count == 1 { return t("Only one part was found, so there is nothing to merge.") }

        // The header of the first part tells where the data has to end.
        let header = try use(parts[0].file.open()) { try $0.readUpTo(0, 0x440) }
        if header.count < 0x440 { return t("The first part is too small.") }
        if header.u32be(0) == container {
            let expected = known(header.i64be(0x430))
            if size >= expected { return nil }
            return t("The parts are smaller than the package: {0} of {1}. A part is missing or incomplete.", ByteSize.format(size), ByteSize.format(expected))
        }
        if header.u32be(0) != image { return t("The first part is not the start of a PS4 or PS5 package.") }
        let place = known(header.i64le(0x58))
        let details = try readAcross(parts, place, 0x30)
        if details.isEmpty || details.u32be(0) != container { return t("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.") }
        // The start and the size of its content.
        let expected = Ps5Container.end(0, details.i64be(0x20), details.i64be(0x28))
        return size - place < expected ? t("The last part is incomplete: {0} of {1}.", ByteSize.format(size - place), ByteSize.format(expected)) : nil
    }

    /// A damaged number can be larger than every file. As a negative one it would look like a small one.
    private static func known(_ number: Int) -> Int { number < 0 ? .max : number }

    /// Reads bytes at a position of the merged file. Empty when they are not there.
    private static func readAcross(_ parts: [Part], _ position: Int, _ count: Int) throws -> [UInt8] {
        var place = position
        for part in parts {
            let length = part.file.size
            if place < length { return place > length - count ? [] : try use(part.file.open()) { try $0.readAt(place, count) } }
            place -= length
        }
        return []
    }
}
