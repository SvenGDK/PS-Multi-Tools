import UIKit
import UniformTypeIdentifiers

/// Files and folders that the user drags into the app. iOS hands over the ones of the Files app in their own place and makes a copy of all others.
enum DroppedFiles {
    /// Asks for all files and folders. iOS only allows that while the user drops them, so the work must not wait. The answers can take a while.
    /// - Parameter onEnd: Gets what has arrived, and the first error when something is missing.
    @MainActor
    static func load(_ providers: [NSItemProvider], _ onEnd: @escaping @MainActor ([StorageEntry], Error?) -> Void) {
        let group = DispatchGroup(), names = providers.map(\.suggestedName)
        let files = Atomic<[Int: Result<URL, Error>]>([:]), addresses = Atomic<[Int: URL]>([:])
        for (i, provider) in providers.enumerated() {
            guard let type = provider.fileType else { continue }
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { addresses.run { $0[i] = url } }
                    group.leave()
                }
            }
            group.enter()
            provider.loadInPlaceFileRepresentation(forTypeIdentifier: type) { url, isInPlace, error in
                let result = Result {
                    guard let url else { throw error ?? FileNotFoundException() }
                    return isInPlace ? url : try keep(url)
                }
                files.run { $0[i] = result }
                group.leave()
            }
        }
        group.notify(queue: .global(qos: .userInitiated)) {
            let results = files.value.sorted { $0.key < $1.key }.map { i, file in
                Result {
                    let address = addresses.value[i]
                    // Without the content, the address alone is enough when the app may read it.
                    if case .failure = file, let address, (try? address.checkResourceIsReachable()) == true { return try PickedFiles.entry(address) }
                    return try PickedFiles.entry(named(file.get(), address?.lastPathComponent, suggested: names[i]))
                }
            }
            let entries = results.compactMap { try? $0.get() }
            let error = results.lazy.compactMap { if case let .failure(error) = $0 { error } else { nil } }.first
            DispatchQueue.main.async { MainActor.assumeIsolated { onEnd(entries, error) } }
        }
    }

    /// iOS deletes its copy right after the call, so it moves to the temporary files of the app.
    private static func keep(_ url: URL) throws -> URL {
        let folder = URL(fileURLWithPath: TemporaryFiles.folder.path).appendingPathComponent("dropped/" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(url.lastPathComponent)
        do { try FileManager.default.moveItem(at: url, to: target) } catch { try FileManager.default.copyItem(at: url, to: target) }
        return target
    }

    /// Some copies have a hidden name that iOS has made up. They get the name of the original back. The one that an app suggests can lack its ending.
    private static func named(_ url: URL, _ name: String?, suggested: String?) throws -> URL {
        let own = url.lastPathComponent
        guard own.hasPrefix(".com.apple."), let clean = (name ?? suggested).map({ FileNames.clean($0, fallback: "") })?.nilIfEmpty, clean != own else { return url }
        let ending = FileNames.ending(own), lacksEnding = name == nil && FileNames.ending(clean).isEmpty && ending != ".tmp"
        let target = url.deletingLastPathComponent().appendingPathComponent(lacksEnding ? clean + ending : clean)
        try FileManager.default.moveItem(at: url, to: target)
        return target
    }
}
