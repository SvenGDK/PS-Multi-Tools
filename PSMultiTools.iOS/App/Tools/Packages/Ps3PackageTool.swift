import SwiftUI

/// Extracts packages of PS3 and PSP.
final class Ps3PackageTool: ExtractorTool {
    override var label: String { t("Package") }

    /// These packages are never split.
    override var help: String? { "" }

    override var extraction: PackageExtraction { Ps3Extraction() }
}

private struct Ps3Extraction: PackageExtraction {
    func read(_ chosen: ChosenPackage) throws -> PackageCard {
        let firmware = try use(open(chosen.file)) { try $0.readSfo().map(SfoKeys.firmware) ?? "" }
        return try cardOf(chosen, more: [firmware.isEmpty ? "" : t("needs firmware {0}", firmware)])
    }

    func list(_ chosen: ChosenPackage, _ operation: Operation) throws -> [ListedFile] {
        try use(open(chosen.file)) { package in
            if let problem = package.filesProblem { throw UserException(problem) }
            return package.entries.filter { !$0.isFolder }.map { ListedFile(path: $0.name, size: $0.size) }
        }
    }

    func extract(_ chosen: ChosenPackage, _ paths: Set<String>?, _ operation: Operation, _ target: () throws -> StorageFolder) throws -> ToolResult {
        try use(open(chosen.file)) { package in
            if let problem = package.filesProblem { throw UserException(problem) }
            let folder = try target()
            try package.extract(folder, operation, filter: paths.map { paths in { paths.contains($0.name) } })
            let count = paths?.count ?? package.entries.filter { !$0.isFolder }.count
            return ToolResult(t(count, "{0} file was extracted.", "{0} files were extracted.", count), files: [folder])
        }
    }

    private func open(_ file: StorageFile) throws -> NpPackage {
        let package = try NpPackage.open(file)
        if package.platform != .vita { return package }
        package.close()
        throw UserException(t("This package is for the PS Vita. Use the tool \"PS Vita package extractor\"."))
    }
}
