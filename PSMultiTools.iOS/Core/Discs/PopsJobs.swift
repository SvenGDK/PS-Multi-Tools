import Foundation

/// Where the tracks of a VCD file start, compared with the disc.
enum PopsGap: Int, CaseIterable {
    case asOnDisc = 0
    case later = 2
    case earlier = -2

    var seconds: Int { rawValue }

    var label: String {
        switch self {
        case .asOnDisc: return t("As on the disc")
        case .later: return t("2 seconds later (gap++)")
        case .earlier: return t("2 seconds earlier (gap--)")
        }
    }

    var help: String {
        switch self {
        case .asOnDisc: return t("For all games that play the music at the right moment.")
        case .later: return t("If the music starts too early, for example with some disc images made by CDRWIN.")
        case .earlier: return t("If the music starts too late.")
        }
    }
}

/// Converts PS1 dumps to VCD files for POPS and back, with suggested names and the result in words.
enum PopsJobs {
    /// True for a file that is converted to BIN/CUE. All others become VCD files.
    static func isVcd(_ name: String) -> Bool { FileNames.ending(name) == ".vcd" }

    /// Suggested name of the VCD file for a CUE sheet or BIN file.
    static func vcdName(_ source: String) -> String { FileNames.stem(source) + ".VCD" }

    /// Suggested name of the CUE sheet for a VCD file.
    static func cueName(_ source: String) -> String { FileNames.stem(source) + ".cue" }

    /// Files that ``extract`` would replace: the sheet, its BIN file or both.
    static func existing(_ folder: StorageFolder, _ cueName: String) throws -> [StorageFile] {
        try [cueName, BinMerger.binNameOf(cueName)].compactMap { try folder.find($0) as? StorageFile }
    }

    /// The name itself, or "Name (2).cue" when the sheet or its BIN file exists already.
    static func freeCueName(_ folder: StorageFolder, _ cueName: String) throws -> String {
        let index = FolderIndex(root: folder)
        let stem = FileNames.stem(cueName)
        var name = stem + ".cue"
        var number = 2
        while try !index.existing([name, BinMerger.binNameOf(name)]).isEmpty {
            name = "\(stem) (\(number)).cue"
            number += 1
        }
        return name
    }

    /// Creates a VCD file.
    /// - Parameters:
    ///   - source: CUE sheet or BIN file. Disc images with one BIN file per track work, too.
    ///   - near: The files next to the source.
    static func create(
        _ source: StorageFile, _ near: Neighbours, _ folder: StorageFolder, _ name: String, _ options: PopsOptions, _ operation: Operation
    ) throws -> JobOutcome {
        let sheet = try CueSheet.open(source, near: near)
        operation.log(Texts.listOf([t(sheet.tracks.count, "{0} track", "{0} tracks", sheet.tracks.count), Msf.format(sheet.sectorCount)]))
        let image = try PopsImage.create(sheet, folder, name, options, operation)
        return JobOutcome(message: t("{0} is ready for POPS.", image.name), files: [image])
    }

    /// Writes the CUE sheet and the BIN file of a VCD file.
    static func extract(_ source: StorageFile, _ folder: StorageFolder, _ cueName: String, _ operation: Operation) throws -> JobOutcome {
        let files = try PopsImage.extract(source, folder, cueName, operation)
        return JobOutcome(message: t("{0} and its CUE sheet are ready.", files.bins[0].name), files: [files.cue] + files.bins)
    }
}
