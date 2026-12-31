import PhotosUI

/// Lets the user choose one picture of the photo library. iOS shows the library itself, so the app needs no permission.
@MainActor
final class PhotoPicker: NSObject, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    /// Keeps the picker until the user has decided.
    private static var current: PhotoPicker?
    private var onEnd: ((NSItemProvider?) -> Void)?

    /// Name and content of the picture, nil when the user goes back.
    static func choose() async throws -> (name: String, data: [UInt8])? {
        #if DEBUG
        if let picked = TestHooks.takePicked() { return try picked.first.map { ($0.lastPathComponent, [UInt8](try Data(contentsOf: $0))) } }
        #endif
        guard let top = Screens.top else { return nil }
        let chosen = await withCheckedContinuation { (next: CheckedContinuation<NSItemProvider?, Never>) in
            let delegate = PhotoPicker()
            delegate.onEnd = { next.resume(returning: $0) }
            current = delegate
            var options = PHPickerConfiguration()
            options.filter = .images
            options.preferredAssetRepresentationMode = .current
            let picker = PHPickerViewController(configuration: options)
            picker.delegate = delegate
            picker.presentationController?.delegate = delegate
            top.present(picker, animated: true)
        }
        current = nil
        guard let chosen else { return nil }
        let type = chosen.registeredTypeIdentifiers.compactMap { UTType($0) }.first { $0.conforms(to: .image) } ?? .image
        // A picture that is only on the internet comes to the device first.
        let data: Data = try await withCheckedThrowingContinuation { next in
            _ = chosen.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
                if let data { next.resume(returning: data) } else { next.resume(throwing: error ?? IOException()) }
            }
        }
        return ((chosen.suggestedName ?? "photo") + (type.preferredFilenameExtension.map { "." + $0 } ?? ""), [UInt8](data))
    }

    private func end(_ choice: NSItemProvider?) {
        onEnd?(choice)
        onEnd = nil
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        end(results.first?.itemProvider)
    }

    /// The user has closed the picker with a swipe.
    func presentationControllerDidDismiss(_ controller: UIPresentationController) { end(nil) }
}
