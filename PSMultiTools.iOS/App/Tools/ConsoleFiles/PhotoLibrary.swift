import ImageIO
import Photos
import UIKit

/// Puts pictures and videos into the photo library of the device. The app may only add something, it never sees what is in the library.
enum PhotoLibrary {
    /// Asks for the permission when iOS does not know the answer of the user yet.
    static func isAllowed() async -> Bool { await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized }

    /// True for files that the library takes. WebM videos and JPEG XR pictures of the PS5 only open in other apps. Belongs on a worker thread.
    static func takes(_ file: StorageFile) -> Bool { kindOf(file) != nil }

    /// Adds a file with its own date, and waits until the library has a copy. Belongs on a worker thread.
    static func add(_ file: StorageFile) throws {
        guard let (type, url) = kindOf(file) else { throw UserException(t("iOS cannot put {0} into the photo library.", file.name)) }
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = file.name
        let time = file.modified
        try PHPhotoLibrary.shared().performChangesAndWait {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: type, fileURL: url, options: options)
            if time > 0 { request.creationDate = Date(timeIntervalSince1970: Double(time) / 1000) }
        }
    }

    private static func kindOf(_ file: StorageFile) -> (PHAssetResourceType, URL)? {
        guard let file = file as? DiskFile else { return nil }
        let url = URL(fileURLWithPath: file.path)
        switch FileNames.ending(file.name) {
        case ".mp4", ".m4v", ".mov": return UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(file.path) ? (.video, url) : nil
        case ".jpg", ".jpeg", ".png", ".avif", ".heic":
            // The beginning of the file is enough to see that it is a picture.
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetType(source) != nil, CGImageSourceGetCount(source) > 0 else { return nil }
            return (.photo, url)
        default: return nil
        }
    }
}
