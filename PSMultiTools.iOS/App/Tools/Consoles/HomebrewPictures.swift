import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Converts pictures of the user, for example photos, into the format and size that the pages of websrv use. This takes time, so it belongs on a worker thread.
enum HomebrewPictures {
    /// Icons of the console have this size.
    static let icon = 512
    /// Pictures of ROMs can be covers with small text.
    static let rom = 1024
    private static let quality = 0.92

    /// A PNG or JPG file with sides of at most `size` pixels. A file that fits already stays as it is.
    static func convert(_ picture: [UInt8], _ size: Int, isPng: Bool) throws -> [UInt8] {
        let type = (isPng ? UTType.png : .jpeg).identifier as CFString
        if isFitting(picture, size, type) { return picture }
        guard let image = decode(picture, size).flatMap({ draw($0, size, isPng: isPng) }), let result = encode(image, type) else {
            // Tells which formats work when this is none of them.
            _ = try Pictures.sizeOf(picture)
            throw UserException(t("The picture is damaged."))
        }
        return result
    }

    private static func isFitting(_ picture: [UInt8], _ size: Int, _ type: CFString) -> Bool {
        guard let source = CGImageSourceCreateWithData(Data(picture) as CFData, nil), CGImageSourceGetType(source) == type,
              let known = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = known[kCGImagePropertyPixelWidth] as? Int, let height = known[kCGImagePropertyPixelHeight] as? Int else { return false }
        // Cameras store a photo lying and note its direction. Not every browser turns it.
        return max(width, height) <= size && (known[kCGImagePropertyOrientation] as? Int ?? 1) == 1
    }

    /// The upright picture, not much larger than needed. iOS does not know the textures and the HDR screenshots of the consoles.
    private static func decode(_ picture: [UInt8], _ size: Int) -> CGImage? {
        if DdsImage.isDds(picture) { return (try? DdsImage.decode(picture))?.cgImage() }
        if JpegXrImage.isJpegXr(picture) { return (try? JpegXrImage.decode(picture, minSize: size))?.cgImage() }
        return Bitmaps.decode(picture, size)
    }

    /// The picture in its new size and in the usual colors of the web. The browser of the console does not know the wide colors of photos.
    private static func draw(_ image: CGImage, _ size: Int, isPng: Bool) -> CGImage? {
        let factor = min(1, Double(size) / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * factor).rounded())), height = max(1, Int((Double(image.height) * factor).rounded()))
        let hasAlpha = isPng && ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let alpha = hasAlpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        guard let colors = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colors, bitmapInfo: alpha.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func encode(_ image: CGImage, _ type: CFString) -> [UInt8]? {
        let result = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(result, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(target) ? [UInt8](result as Data) : nil
    }
}

/// Loads the pictures of ROMs one after the other and remembers the last ones.
@MainActor @Observable
final class RomPictures {
    private nonisolated static let side = 320
    private static let memory = 32 << 20

    @ObservationIgnored private let manager: HomebrewManager
    private var pictures: [String: CGImage] = [:]
    /// The paths of the pictures. The one that was used last stands at the end.
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var missing: Set<String> = []
    @ObservationIgnored private var isLoading = false
    /// The rows that wait for their turn. They get false when they are not visible any more.
    @ObservationIgnored private var waiting: [(id: UUID, next: CheckedContinuation<Bool, Never>)] = []

    /// Changes when pictures have to be loaded again, so the visible rows ask for theirs once more.
    private(set) var version = 0

    init(_ manager: HomebrewManager) { self.manager = manager }

    func cached(_ rom: FtpEntry) -> CGImage? { pictures[rom.path] }

    func load(_ entry: HomebrewEntry, _ rom: FtpEntry) async {
        if pictures[rom.path] != nil {
            use(rom.path)
            return
        }
        if missing.contains(rom.path) { return }
        if await !enter() { return }
        defer { leave() }
        if Task.isCancelled || pictures[rom.path] != nil || missing.contains(rom.path) { return }
        let manager = manager, before = version
        let found = await inBackground { Result { try manager.picture(entry, rom, Operation()).flatMap { Bitmaps.decode($0, Self.side) } } }
        // After an error the row keeps its symbol, and the next visit tries it again.
        guard version == before, case let .success(picture) = found else { return }
        if let picture { keep(rom.path, picture) } else { missing.insert(rom.path) }
    }

    func clear() {
        pictures = [:]
        order = []
        missing = []
        version += 1
    }

    func forget(_ rom: FtpEntry) {
        pictures[rom.path] = nil
        order.removeAll { $0 == rom.path }
        missing.remove(rom.path)
        version += 1
    }

    private func use(_ path: String) {
        order.removeAll { $0 == path }
        order.append(path)
    }

    private func keep(_ path: String, _ picture: CGImage) {
        pictures[path] = picture
        use(path)
        var size = pictures.values.reduce(0) { $0 + $1.bytesPerRow * $1.height }
        while size > Self.memory, order.count > 1, let old = pictures.removeValue(forKey: order.removeFirst()) { size -= old.bytesPerRow * old.height }
    }

    /// Waits for the turn of a row. False when the row has left the screen before.
    private func enter() async -> Bool {
        if !isLoading {
            isLoading = true
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { next in if Task.isCancelled { next.resume(returning: false) } else { waiting.append((id, next)) } }
        } onCancel: {
            Task { @MainActor in self.stopWaiting(id) }
        }
    }

    private func stopWaiting(_ id: UUID) {
        if let index = waiting.firstIndex(where: { $0.id == id }) { waiting.remove(at: index).next.resume(returning: false) }
    }

    private func leave() { if waiting.isEmpty { isLoading = false } else { waiting.removeFirst().next.resume(returning: true) } }
}

/// A picture that the user has chosen in the photo library or in the Files app.
struct ChosenPicture {
    private static let maxSize = 64 << 20
    private static let endings = ["png", "jpg", "jpeg", "heic", "webp", "gif", "bmp", "dds", "jxr"]

    private enum Place { case photos, files }

    let name: String
    /// The content. A file is only read when a job asks for it.
    let read: () throws -> [UInt8]

    /// Nil when the user goes back.
    @MainActor
    static func ask(_ title: String) async throws -> ChosenPicture? {
        let places = [DialogChoice(value: Place.photos, title: t("Photos"), icon: .images), DialogChoice(value: .files, title: t("Files"), icon: .folder)]
        switch await AppHost.shared.dialogs.choose(title, places) {
        case .photos:
            // The list has to be gone before iOS opens the photo library.
            _ = await Screens.settledTop()
            return try await PhotoPicker.choose().map { photo in ChosenPicture(name: photo.name) { photo.data } }
        case .files: return await AppHost.shared.pickers.file(endings).map { file in ChosenPicture(name: file.name) { try file.readAll(maxSize: maxSize) } }
        case nil: return nil
        }
    }
}
