import Foundation

/// The files in the image of a package, given by a class that can open images.
protocol Ps5ImageContent: Closeable {
    /// Paths with "/" from the root of the app, for example "sce_module/libc.prx".
    var paths: [String] { get }

    /// The first bytes of a file, less when the file is smaller.
    func readStart(_ path: String, _ count: Int) throws -> [UInt8]
}

/// Checks a PS5 package before it goes to a console. It knows the rules of kstuff.
enum Ps5PackageCheck {
    /// - Parameters:
    ///   - contentId: The content ID that the package has to have, or "".
    ///   - withContent: Reads the complete package and compares it with its checksums.
    ///   - openImage: Opens the image of a fake-signed package, so its programs can be checked, too. Nil leaves this check out.
    static func run(_ package: Ps5Package, _ contentId: String, _ withContent: Bool, _ operation: Operation,
                    openImage: (() throws -> Ps5ImageContent)? = nil) throws -> CheckReport {
        try operation.begin(t("Reading the package"))
        operation.log(Texts.listOf([package.title, package.contentId.withVisibleSigns]))
        var lines: [CheckLine] = []

        // The log has everything, the page only what is of interest.
        func add(_ report: [CheckLine], withPassed: Bool) -> Bool {
            for line in report {
                operation.log(Texts.titled(line.name, line.text))
                if withPassed || line.state != .right { lines.append(line) }
            }
            return !report.contains { $0.state == .wrong }
        }

        let isAccepted = add(try Ps5PackageValidator.validate(package.source, package.opened, contentId), withPassed: false)
        if isAccepted { lines.insert(CheckLine(state: .right, name: t("Structure"), text: t("The package is complete ({0}).", ByteSize.format(package.size))), at: 0) }
        if package.isFakeSigned { lines.append(CheckLine(state: .right, name: t("Image"), text: t("It is fake-signed, so kstuff can read it."))) }

        var programs: [CheckLine] = []
        if let openImage, package.isFakeSigned && package.isComplete { programs = try checkPrograms(package, openImage, operation) }
        lines += programs
        let canStart = !programs.contains { $0.state == .wrong }

        var isUndamaged = true
        if withContent && package.isComplete {
            try operation.report(0, package.size, text: t("Comparing the checksums"))
            isUndamaged = add(try Ps5PackageChecksums(source: package.source, container: package.container).check(operation), withPassed: true)
        }
        let (state, summary) = judge(package, isAccepted, canStart, isUndamaged, withContent)
        return CheckReport(state: state, summary: summary, lines: lines)
    }

    private static func judge(_ package: Ps5Package, _ isAccepted: Bool, _ canStart: Bool, _ isUndamaged: Bool, _ withContent: Bool) -> (CheckState, String) {
        if !isUndamaged { return (.wrong, t("The package is damaged. Download or copy it again.")) }
        if package.metadataName != package.name || (!package.isImage && package.name.hasSuffixIgnoreCase("_sc.pkg")) {
            return (.wrong, t("This is a part of a split package. Merge all parts and check the result."))
        }
        if !package.isImage { return (.wrong, t("This file only has the details of a package. A console cannot install it.")) }
        if !isAccepted { return (.wrong, t("A console cannot install this package.")) }
        if package.type == .retail { return (.warning, t("The package comes from the store. Only a console with a license for it can use it.")) }
        if !package.isFakeSigned { return (.warning, t("kstuff refuses this package. Only consoles for developers can install it.")) }
        if !canStart { return (.warning, t("kstuff accepts this package, but the app in it cannot start.")) }
        return (.right, withContent ? t("kstuff accepts this package, and the file is undamaged.") : t("kstuff accepts this package."))
    }

    private static func checkPrograms(_ package: Ps5Package, _ openImage: () throws -> Ps5ImageContent, _ operation: Operation) throws -> [CheckLine] {
        try operation.begin(t("Reading the programs"))
        do {
            return try use(openImage()) { image in
                let paths = image.paths.filter(Ps5Programs.hasModuleName)
                let programs = try paths.map { path in
                    try operation.throwIfCancelled()
                    return Ps5Programs.inspectPacked(path, try image.readStart(path, Ps5Programs.headerWindow))
                }.filter { $0.kind != .notExecutable }.sorted(by: Ps5Programs.order)
                let hasMain = paths.contains { $0.equalsIgnoreCase(Ps5Programs.mainProgram) }
                return Ps5LaunchCheck.describeStart(programs, hasMain, package.param, package.isAddOn) + Ps5LaunchCheck.describePrograms(programs, operation)
            }
        } catch let error where error is UserException || error is EOFException {
            return [CheckLine(state: .wrong, name: t("Programs"), text: describe(error))]
        }
    }
}
