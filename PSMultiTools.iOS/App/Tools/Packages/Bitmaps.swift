import ImageIO
import SwiftUI

/// Reads PNG, JPG, JPEG XR, WebP, GIF, BMP and DDS pictures. This takes time, so it belongs on a worker thread.
enum Bitmaps {
    /// The upright picture. Its longer side has at most `size` pixels, and never more than in the file. Nil when the data is no picture.
    static func decode(_ data: [UInt8], _ size: Int) -> CGImage? {
        // The copies that the system makes on the way are large, so they must not wait for the end of the thread.
        autoreleasepool { read(data, max(1, size)) }
    }

    private static func read(_ data: [UInt8], _ size: Int) -> CGImage? {
        if JpegXrImage.isJpegXr(data) { return (try? JpegXrImage.decode(data, minSize: size))?.smaller(size).cgImage() }
        if DdsImage.isDds(data) { return (try? DdsImage.decode(data))?.smaller(size).cgImage() }
        guard let source = CGImageSourceCreateWithData(Data(data) as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// Gives a view its picture as soon as another thread has decoded it. Nil until then, and for data that is no picture.
struct DecodedPicture<Content: View>: View {
    private let data: [UInt8]?
    private let size: Int
    private let content: (CGImage?) -> Content
    @State private var picture: CGImage?

    /// - Parameter size: Pixels of the longer side that the view needs.
    init(_ data: [UInt8]?, size: Int, @ViewBuilder content: @escaping (CGImage?) -> Content) {
        self.data = data
        self.size = size
        self.content = content
    }

    var body: some View {
        content(picture).task(id: data) {
            let data = data, size = size
            let decoded = await inBackground { data.flatMap { Bitmaps.decode($0, size) } }
            if !Task.isCancelled { picture = decoded }
        }
    }
}

/// The square icon of a game, or a symbol when it has none.
struct GameIcon: View {
    private let data: [UInt8]?
    private let fallback: AppIcon
    private let size: CGFloat

    init(_ data: [UInt8]?, _ fallback: AppIcon, size: CGFloat) {
        self.data = data
        self.fallback = fallback
        self.size = size
    }

    var body: some View { DecodedPicture(data, size: 320) { SquareIcon(picture: $0, fallback: fallback, size: size) } }
}

/// A decoded icon in a square.
struct SquareIcon: View {
    let picture: CGImage?
    let fallback: AppIcon
    let size: CGFloat

    var body: some View {
        ZStack {
            palette.bgControl
            if let picture { Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill() } else { IconView(fallback, size: size * 0.5).foregroundStyle(palette.fgDim) }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: min(12, size * 0.2)))
        .accessibilityHidden(true)
    }
}
