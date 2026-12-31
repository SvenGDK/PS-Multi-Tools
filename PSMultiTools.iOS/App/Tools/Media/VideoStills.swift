import AVFoundation
import UIKit
import WebKit

/// One picture of a video, for the list and for the time before the video plays. The functions block, so they belong on a worker thread.
enum VideoStills {
    static func read(_ file: StorageFile, _ side: Int) throws -> ShownPicture {
        guard let address = addressOf(file) else { throw noPreview() }
        if WebVideo.plays(file.name) { return try WebStills.read(file, side) }
        let done = CountDown(), result = Atomic<Result<ShownPicture, Error>>(.failure(CancellationException()))
        Task.detached {
            do { result.value = .success(try await still(address, side)) } catch { result.value = .failure(error) }
            done.countDown()
        }
        done.wait()
        return try result.value.get()
    }

    fileprivate static func noPreview() -> UserException { UserException(t("There is no preview for this kind of file.")) }

    /// The first pictures are often black, so this takes a later one.
    private static func still(_ address: URL, _ side: Int) async throws -> ShownPicture {
        let asset = AVURLAsset(url: address)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw noPreview() }
        let (size, turn) = try await track.load(.naturalSize, .preferredTransform)
        let length = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        let time = length.isFinite ? min(length / 4, 3) : 0
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        let shown = CGRect(origin: .zero, size: size).applying(turn)
        return ShownPicture(image: image, width: Int(shown.width.rounded()), height: Int(shown.height.rounded()))
    }
}

/// Single pictures of WebM videos. Only WebKit knows this format, so a page that nobody sees shows the video for a moment and draws the picture.
@MainActor
private final class WebStills {
    /// The page stays for the next videos of a list, but not for longer.
    private static let kept = 6.0
    private nonisolated static let longest = 8000
    /// Takes a file to the main thread.
    private struct Order: @unchecked Sendable {
        let file: StorageFile
    }

    /// The page can only do one thing at a time.
    private nonisolated static let turn = Lock()
    private static var current: WebStills?

    private let page = WebPlayer()
    private var side = 0
    private var onEnd: ((ShownPicture?) -> Void)?
    private var closing: DispatchWorkItem?

    nonisolated static func read(_ file: StorageFile, _ side: Int) throws -> ShownPicture {
        guard WebVideo.isSupported else { throw WebVideo.tooOld() }
        let order = Order(file: file)
        return try turn.run {
            let done = CountDown(), result = Atomic<ShownPicture?>(nil)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let page = current ?? WebStills()
                    current = page
                    page.read(order.file, side) {
                        result.value = $0
                        done.countDown()
                    }
                }
            }
            if !done.wait(milliseconds: longest) { DispatchQueue.main.async { MainActor.assumeIsolated { close() } } }
            guard let picture = result.value else { throw VideoStills.noPreview() }
            return picture
        }
    }

    private static func close() {
        current?.page.close()
        current = nil
    }

    private init() {
        // WebKit stops pages that are in no window. Behind the page of the app nobody sees it.
        page.onView = { web in
            web.frame = CGRect(x: 0, y: 0, width: 64, height: 36)
            Screens.window?.insertSubview(web, at: 0)
        }
        page.onMessage = { [weak self] in self?.onMessage($0) }
        page.open()
    }

    private func read(_ video: StorageFile, _ side: Int, _ onEnd: @escaping (ShownPicture?) -> Void) {
        closing?.cancel()
        self.side = side
        self.onEnd = onEnd
        page.file.use { try video.open() }
        if page.isLoaded { draw() }
    }

    private func onMessage(_ message: PageMessage) {
        switch message.name {
        case "loaded": draw()
        case "lost": finish(nil)
        default: break
        }
    }

    private func draw() {
        page.web.callAsyncJavaScript("return await player.still(side)", arguments: ["side": side], in: nil, in: .page) { [weak self] result in
            // When iOS has ended the process, a new page tries it again.
            if case let .failure(error) = result, (error as? WKError)?.code == .webContentProcessTerminated { return }
            let facts = (try? result.get()) as? [String: Any]
            let image = (facts?["picture"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0)?.cgImage }
            self?.finish(image.map { ShownPicture(image: $0, width: facts?["width"] as? Int ?? $0.width, height: facts?["height"] as? Int ?? $0.height) })
        }
    }

    private func finish(_ picture: ShownPicture?) {
        page.file.use(nil)
        onEnd?(picture)
        onEnd = nil
        // Whatever went wrong, the next video gets a new page.
        if picture == nil { return Self.close() }
        let closing = DispatchWorkItem { MainActor.assumeIsolated { Self.close() } }
        self.closing = closing
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.kept, execute: closing)
    }
}
