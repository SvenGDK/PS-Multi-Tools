import Foundation

/// What a list of packages and an installer on the console need to know about a package of PS4 or PS5.
struct PackageSummary {
    /// The installers on the consoles need no larger one.
    private static let largestIcon = 4 << 20

    /// The console that the package is made for. A PS5 also installs packages of the PS4.
    let console: ConsoleId
    /// Title of the game, else its ID, else the file name.
    let title: String
    let titleId: String
    let contentId: String
    let kind: PackageKind
    /// For example "01.05", "" when unknown.
    let version: String
    /// The name that the installation services use for the content: GD, AC, AL, DP or "".
    let contentTypeName: String
    /// Size that the header states. In a package for debug mode the installation data behind it is not included.
    let packageSize: Int
    /// Size of the file, or of all parts together.
    let fileSize: Int
    /// The 32 bytes at 0xFE0 of a PS4 package as hex text, "" for the PS5.
    let digest: String
    /// The icon as PNG, or nil.
    let icon: [UInt8]?
    /// True for a PS5 file without the app itself, for example the last part of a split package. A console cannot install it.
    let hasOnlyDetails: Bool

    /// False when the end of the file is missing.
    var isComplete: Bool { fileSize >= packageSize }

    static func read(_ file: StorageFile) throws -> PackageSummary { try use(file.open()) { try read($0, file.name) } }

    /// Reads the headers, the parameters and the icon, a few small pieces of the package. The source stays open.
    /// Fails with a clear message when it is no package of PS4 or PS5.
    /// - Parameter source: The package, or all parts of a split one, see ``PackageSet/open()``.
    static func read(_ source: RandomSource, _ name: String) throws -> PackageSummary {
        // Closing a slice does not close the source.
        let kept = ReadAheadSource.of(try source.slice(0, source.size))
        switch try PackageInfo.kindOf(kept) {
        case .ps4Package: return try use(Ps4Package.open(kept, name)) { try of($0) }
        case .ps5Package: return try use(Ps5Package.open(kept, name)) { try of($0) }
        default: throw UserException(Ps5Package.middlePartProblem(name) ?? t("{0} is not a package of the PS4 or PS5.", name))
        }
    }

    private static func of(_ package: Ps4Package) throws -> PackageSummary {
        let sfo = try package.readSfo()
        let icon = try package.readFile("icon0.png", maxSize: largestIcon)
        return PackageSummary(
            console: .ps4, title: titleOf(sfo?.text("TITLE") ?? "", package.titleId, package.name), titleId: package.titleId, contentId: package.contentId,
            kind: package.kind, version: sfo.map { $0.text("APP_VER").nilIfEmpty ?? $0.text("VERSION") } ?? "", contentTypeName: package.contentTypeName,
            packageSize: package.expectedSize, fileSize: package.size, digest: package.headerDigest.toHex(), icon: icon?.isEmpty == false ? icon : nil,
            hasOnlyDetails: false
        )
    }

    private static func of(_ package: Ps5Package) throws -> PackageSummary {
        let icon = try package.readIcon()
        return PackageSummary(
            console: .ps5, title: titleOf(package.title, package.titleId, package.name), titleId: package.titleId, contentId: package.contentId,
            kind: package.isAddOn ? .addOn : package.isUpdate ? .update : .game, version: package.version, contentTypeName: package.contentTypeName,
            packageSize: package.packageSize, fileSize: package.size, digest: "", icon: (icon?.count ?? 0) <= largestIcon ? icon : nil, hasOnlyDetails: !package.isImage
        )
    }

    private static func titleOf(_ title: String, _ titleId: String, _ name: String) -> String { oneLine(title).nilIfEmpty ?? titleId.nilIfEmpty ?? FileNames.stem(name) }
}
