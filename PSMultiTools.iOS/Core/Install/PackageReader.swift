import Foundation

/// Reads title, icon and version of packages for the sender.
enum PackageReader {
    /// The packages of the chosen files, and one message for every file that cannot be sent.
    struct Found {
        let packages: [SendPackage]
        let problems: [String]
    }

    /// Reads files that belong together, for example a game and its update. The parts of a split package become one entry, and the console gets them as one file.
    static func fromFiles(_ files: [StorageFile], _ operation: Operation) throws -> Found {
        var packages: [SendPackage] = []
        var problems: [String] = []
        for (i, file) in files.enumerated() {
            try operation.report(i, files.count, text: file.name)
            do {
                packages.append(try fromFile(file, files))
            } catch {
                problems.append(describe(error))
            }
        }
        return Found(packages: packages.distinctBy(\.key), problems: problems.distinct())
    }

    private static func fromFile(_ file: StorageFile, _ others: [StorageFile]) throws -> SendPackage {
        do {
            return try create(file.name, keyOf(file)) { try file.open() }
        } catch let error as UserException {
            // One part of a split package is no package of its own.
            guard let set = try PackageMerger.findWith(file, others) else {
                throw PackageMerger.isPart(file.name) ? UserException(t("{0} is one part of a split package. Add all of its parts at once.", file.name)) : error
            }
            return try create("\(set.name).pkg", keyOf(set.parts[0])) { try set.open() }
        }
    }

    private static func keyOf(_ file: StorageFile) -> String { "\(file.location)|\(file.modified)" }

    /// Reads a package on a web server without downloading it.
    /// - Parameter isRelayed: This device loads the package and passes it on. Otherwise the console loads it itself.
    static func fromAddress(_ address: String, _ isRelayed: Bool, _ operation: Operation) throws -> SendPackage {
        if isRelayed { return try create(HttpSource.nameOf(address).nilIfEmpty ?? address, address) { try HttpSource.open(address) } }
        let file = try FileDownload().probe(address, operation: operation)
        let title = FileNames.stem(file.fileName).nilIfEmpty ?? hostOf(address)
        if !file.canResume { return SendPackage(title: title, fileName: file.fileName, key: address, size: file.size ?? 0, address: address) }
        // The addresses of some servers end after a while, so the console gets the one that the user has entered.
        return try create(file.fileName, address, address: address) { try HttpSource.open(address) }
    }

    /// A package whose address does not answer this device. The console may still reach it.
    static func unknown(_ address: String) -> SendPackage {
        let name = HttpSource.nameOf(address)
        return SendPackage(title: name.nilIfEmpty ?? hostOf(address), fileName: name, key: address, size: 0, address: address)
    }

    private static func hostOf(_ address: String) -> String { WebAddress.hostOf(address) ?? address }

    /// - Parameter address: Set when the console loads the package from there by itself.
    private static func create(_ name: String, _ key: String, address: String? = nil, _ open: @escaping () throws -> RandomSource) throws -> SendPackage {
        let summary = try use(open()) { try PackageSummary.read($0, name) }
        if summary.hasOnlyDetails { throw UserException(t("{0} only contains the details of a PS5 package. Merge the parts of the package first.", name)) }
        if !summary.isComplete {
            let missing = ByteSize.format(summary.packageSize - summary.fileSize)
            throw UserException(t("{0} is incomplete: {1} is missing at the end. Download it again, or merge its parts first.", name, missing))
        }
        let order = switch summary.kind {
        case .game: 0
        case .update: 1
        case .addOn: 2
        default: 3
        }
        return SendPackage(
            title: summary.title, fileName: name, key: key, size: summary.fileSize, contentId: summary.contentId, contentType: summary.contentTypeName.nilIfEmpty ?? "GD",
            digest: summary.digest.uppercased(), icon: summary.icon, order: order,
            kindText: Texts.listOf([summary.kind.label, summary.version.isEmpty ? nil : t("Version {0}", summary.version)]),
            isForPs5: summary.console == .ps5, address: address, open: address == nil ? open : nil)
    }
}
