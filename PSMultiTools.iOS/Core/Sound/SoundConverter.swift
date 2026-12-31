import Foundation

/// Saves AT9 sounds as WAV files. The other direction needs a program of the console maker that does not exist for phones.
enum SoundConverter {
    /// Name of the WAV file when the user chooses none.
    static func waveName(_ name: String) -> String { FileNames.stem(name) + ".wav" }

    /// Writes the WAV file and adds its name and format to the log.
    /// - Parameter name: Name of the new file, nil for ``waveName(_:)``.
    @discardableResult
    static func toWave(_ file: StorageFile, _ folder: StorageFolder, _ operation: Operation, format: WaveFormat = .pcm16, name: String? = nil) throws -> StorageFile {
        let result = try Atrac9File.open(file).saveWave(folder, name ?? waveName(file.name), format, operation)
        operation.log(Texts.titled(result.name, try SoundInfo.read(result).description))
        return result
    }
}
