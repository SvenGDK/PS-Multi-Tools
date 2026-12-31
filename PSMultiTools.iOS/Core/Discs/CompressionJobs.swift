import Foundation

/// Compresses disc images to CSO or ZSO and back, with the choices of the page, suggested names and the result in words.
enum CompressionJobs {
    static let levels = 1...9

    static let defaultLevel = 7

    /// Block sizes in bytes. Larger blocks make the file smaller, but need a reader that supports them.
    static let blockSizes = [2048, 16384, 32768, 65536]

    /// The formats that can be written.
    static let writableFormats: [CompressedIsoFormat] = [.cso, .zso]

    static func formatLabel(_ format: CompressedIsoFormat) -> String {
        switch format {
        case .cso: return t("CSO (works everywhere)")
        case .zso: return t("ZSO (unpacks faster)")
        default: return format.label
        }
    }

    static func levelLabel(_ level: Int) -> String {
        switch level {
        case 1: return t("1 (fast)")
        case 9: return t("9 (small)")
        default: return String(level)
        }
    }

    static func blockSizeLabel(_ blockSize: Int) -> String {
        switch blockSize {
        case 2048: return t("2 KB (standard)")
        case 16384: return t("16 KB")
        case 32768: return t("32 KB")
        case 65536: return t("64 KB")
        default: return ByteSize.format(blockSize)
        }
    }

    /// True for an image that can only be decompressed.
    static func isCompressed(_ name: String) -> Bool { [".cso", ".zso", ".dax", ".ciso", ".ziso"].contains(FileNames.ending(name)) }

    /// Suggested name of the new file. The format is nil for an ISO file.
    static func outputName(_ source: String, _ format: CompressedIsoFormat?) -> String { FileNames.stem(source) + (format?.ending ?? ".iso") }

    static func compress(
        _ source: StorageFile, _ folder: StorageFolder, _ name: String, _ format: CompressedIsoFormat, _ level: Int, _ blockSize: Int, _ operation: Operation
    ) throws -> JobOutcome {
        let original = source.size
        let image = try CompressedIso.compress(source, folder, name, operation, format: format, level: level, blockSize: blockSize)
        let size = image.size
        let text: String
        if original > 0 {
            text = t("{0} was saved ({1}, {2}% of the original).", image.name, ByteSize.format(size), Int((100 * Double(size) / Double(original)).rounded()))
        } else {
            text = t("{0} was saved ({1}).", image.name, ByteSize.format(size))
        }
        return JobOutcome(message: text, files: [image])
    }

    static func decompress(_ source: StorageFile, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> JobOutcome {
        let image = try CompressedIso.decompress(source, folder, name, operation)
        return JobOutcome(message: t("{0} was saved ({1}).", image.name, ByteSize.format(image.size)), files: [image])
    }
}
