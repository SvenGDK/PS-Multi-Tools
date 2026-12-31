import Foundation

/// The DDS versions of pictures. A picture only needs its memory while it is written into the package, because an application can have large ones for every language.
final class DdsPictures {
    /// Memory of a thread.
    private static let memory = 1 << 20

    private let operation: Operation

    /// Number of pixels of all pictures.
    private(set) var pixels = 0

    /// The pictures that are written move this part of the progress bar.
    var progress: Operation

    private let finished = Atomic(0)

    init(operation: Operation) {
        self.operation = operation
        progress = operation
    }

    /// Returns the DDS version of a PNG file, or nil when the file is not a picture that can be read.
    func create(_ file: SourceFile, _ path: String) throws -> SourceFile? {
        let data = try file.read()
        try operation.throwIfCancelled()
        // Projects can have files that only take the place of a picture.
        guard let picture = try? PngDecoder.decode(data) else { return nil }
        pixels += picture.argb.count
        return SourceFile(path: path, size: DdsEncoder.sizeOf(picture.width, picture.height)) { [self] in try encode(PngDecoder.decode(file.read())) }
    }

    private func encode(_ picture: Picture) throws -> RandomSource {
        let workers = Workers(threads: Workers.countFor(Self.memory))
        defer { workers.close() }
        let size = picture.argb.count
        let data = try DdsEncoder.encode(picture, workers, operation) { part in try progress.report(finished.value + Int(part * Double(size)), pixels) }
        finished.add(size)
        return MemorySource(data)
    }
}
