import Foundation

/// What the check of an app folder has found.
struct Ps5LaunchReport {
    let report: CheckReport
    /// The app starts from a package that is built from this folder.
    let canBePacked: Bool
    /// There are programs without a signature.
    let hasUnsigned: Bool
}

/// Tells whether the app in a folder can start, from a package and from the folder itself.
enum Ps5LaunchCheck {
    private static let copiesFolder = "decrypted"
    private static let paramSfo = "sce_sys/param.sfo"
    private static let mostLines = 10

    static func run(_ folder: StorageFolder, _ operation: Operation) throws -> Ps5LaunchReport {
        try operation.begin(t("Reading the programs"))
        var lines: [CheckLine] = []
        let param = try readParam(folder, &lines)
        let files = try findPrograms(folder, operation)
        let hasMain = files.contains { $0.path.equalsIgnoreCase(Ps5Programs.mainProgram) }
        let hasSfo = files.contains { $0.path.equalsIgnoreCase(paramSfo) }
        let programs = try files.filter { Ps5Programs.hasModuleName($0.path) }.map { path, file in
            try operation.throwIfCancelled()
            return try use(file.open()) { try Ps5Programs.inspect(path, $0) }
        }.filter { $0.kind != .notExecutable }.sorted(by: Ps5Programs.order)
        let replaced = param == nil ? [] : try findReplaced(folder, operation)

        // The package builder signs plain programs. A console does not do that for a folder.
        let unsigned = programs.filter { $0.kind == .plainElf }
        let copied = programs.filter { !$0.canStart && replaced.contains($0.path.lowercased()) }
        let others = programs.filter { $0.kind != .plainElf && ($0.canStart || !replaced.contains($0.path.lowercased())) }

        lines += describeStart(programs, hasMain, param, param != nil && param?.category == nil)
        lines += describePrograms(others, operation)
        if !unsigned.isEmpty {
            let text = Texts.sentences(Texts.sentence(names(unsigned)), t("Building a package signs them. For a folder, use \"Fake sign programs\"."))
            lines.append(CheckLine(state: .warning, name: t("Not signed"), text: text))
        }
        if !copied.isEmpty {
            let text = Texts.sentences(Texts.sentence(names(copied)), t("A package uses their readable copies from the folder \"decrypted\"."))
            lines.append(CheckLine(state: .warning, name: t("Encrypted"), text: text))
        }
        if hasSfo { lines.append(CheckLine(state: .warning, name: "param.sfo", text: t("The PS5 does not start apps that contain this file. A package leaves it out."))) }
        for program in unsigned + copied { operation.log(Texts.titled(program.path, program.note)) }

        let canBePacked = !lines.contains { $0.state == .wrong }
        let canStart = canBePacked && unsigned.isEmpty && copied.isEmpty && !hasSfo
        let report: CheckReport
        if canStart {
            // Add-ons and links have nothing that could start.
            let summary = hasMain ? t("All programs can start from a package and from the folder.") : t("Everything is ready for a package.")
            report = CheckReport(state: .right, summary: summary, lines: lines)
        } else if canBePacked {
            report = CheckReport(state: .warning, summary: t("All programs can start from a package, but not from the folder."), lines: lines)
        } else {
            report = CheckReport(state: .wrong, summary: t("The app cannot start."), lines: lines)
        }
        return Ps5LaunchReport(report: report, canBePacked: canBePacked, hasUnsigned: !unsigned.isEmpty)
    }

    /// Tells whether the app has a program to start.
    static func describeStart(_ programs: [Ps5Program], _ hasMain: Bool, _ param: Ps5ParamInfo?, _ isAddOn: Bool) -> [CheckLine] {
        if hasMain {
            if programs.contains(where: { $0.path.equalsIgnoreCase(Ps5Programs.mainProgram) }) { return [] }
            return [CheckLine(state: .wrong, name: Ps5Programs.mainProgram, text: t("This is not a program."))]
        }
        if let address = param?.deeplinkUri, !address.isEmpty {
            return [CheckLine(state: .right, name: t("Address"), text: t("The app opens {0} and needs no program.", address))]
        }
        if isAddOn { return [CheckLine(state: .right, name: t("Add-on"), text: t("It belongs to a game and needs no program."))] }
        return [CheckLine(state: .wrong, name: Ps5Programs.mainProgram, text: t("The file is missing. It is the program of the app."))]
    }

    /// One line for all programs that are right, one for all that are encrypted, and one for each of the others.
    static func describePrograms(_ programs: [Ps5Program], _ operation: Operation) -> [CheckLine] {
        var lines: [CheckLine] = []
        for program in programs { operation.log(Texts.titled(program.path, program.note)) }
        let right = programs.filter(\.canStart).count
        if right > 0 {
            lines.append(CheckLine(state: .right, name: t("Programs"), text: t(right, "{0} program is fake-signed.", "{0} programs are fake-signed.", right)))
        }
        // Games from a disc or from the store have all of their programs encrypted.
        let encrypted = programs.filter { !$0.canStart && $0.kind == .encrypted }
        let wrong = programs.filter { !$0.canStart && $0.kind != .encrypted }
        if !encrypted.isEmpty {
            lines.append(CheckLine(state: .wrong, name: t("Encrypted"), text: t(encrypted.count, "{0} cannot start.", "{0} cannot start.", names(encrypted))))
        }
        for program in wrong.prefix(mostLines) { lines.append(CheckLine(state: .wrong, name: program.path, text: program.note)) }
        let more = wrong.count - mostLines
        if more > 0 {
            let text = t(more, "{0} more cannot start. The log names it.", "{0} more cannot start. The log names them.", more)
            lines.append(CheckLine(state: .wrong, name: t("More programs"), text: text))
        }
        return lines
    }

    private static func readParam(_ folder: StorageFolder, _ lines: inout [CheckLine]) throws -> Ps5ParamInfo? {
        do {
            guard let file = try folder.fileAt("sce_sys/param.json") else { throw UserException(t("The file is missing from the folder sce_sys. The console needs it.")) }
            let param = try Ps5ParamInfo.parse(file.readAll(maxSize: 4 << 20).text())
            lines.append(CheckLine(state: .right, name: "param.json", text: "\(param.title.nilIfEmpty ?? t("No title")), \(param.titleId)"))
            return param
        } catch let error as UserException {
            lines.append(CheckLine(state: .wrong, name: "param.json", text: error.message))
            return nil
        }
    }

    /// All programs and libraries that the console would load, and the file that keeps an app from starting.
    private static func findPrograms(_ folder: StorageFolder, _ operation: Operation) throws -> [(path: String, file: StorageFile)] {
        var files: [(path: String, file: StorageFile)] = []
        try folder.visit(operation) { path, entry in
            let isUsed = !path.hasPrefixIgnoreCase(copiesFolder + "/") && (Ps5Programs.hasModuleName(path) || path.equalsIgnoreCase(paramSfo))
            if isUsed, let file = entry as? StorageFile { files.append((path, file)) }
            return true
        }
        return files
    }

    /// The programs that a package takes from the folder "decrypted", in lower case. Readable copies only take the place of programs that cannot start.
    private static func findReplaced(_ folder: StorageFolder, _ operation: Operation) throws -> Set<String> {
        guard let copies = try (folder.find(copiesFolder) as? StorageFolder)?.walk(operation) else { return [] }
        var paths: Set<String> = []
        for (path, entry) in copies {
            guard let copy = entry as? StorageFile else { continue }
            if try !Ps5Executables.canStart(copy) { return [] }
            if path.hasPrefixIgnoreCase("sce_sys") { continue }
            if let original = try folder.fileAt(path), try !Ps5Executables.canStart(original) { paths.insert(path.lowercased()) }
        }
        return paths
    }

    private static func names(_ programs: [Ps5Program]) -> String { Texts.firstOf(programs.map(\.path), most: 5) }
}
