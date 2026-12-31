import UIKit

/// A tool that shows files in a ``MediaBrowser``, saves copies of them and hands them over to other apps.
@Observable
class MediaTool: Tool {
    @ObservationIgnored let browser = MediaBrowser()

    /// Names of the folders below the output folder that get the copies, from outside to inside.
    var target: [String] { [] }

    /// Saves the chosen files. The tool can ask how before.
    func save(_ items: [MediaItem]) {}

    override func onHidden() {
        // The viewer covers the page, but the user still looks at its files.
        let isCovered = AppHost.shared.navigator.current == .tool(info.id) && AppHost.shared.isVisible && UIApplication.shared.applicationState != .background
        if !isCovered { browser.player.release() }
    }

    /// The ways to save one file, the usual one first.
    func savesOf(_ item: MediaItem) -> [MediaSave] {
        let plain = MediaSave(label: t("Save file")) { self.saveCopies([item], toPng: false, toWave: false) }
        if item.isTexture { return [MediaSave(label: t("Save as PNG")) { self.saveCopies([item], toPng: true, toWave: false) }, plain] }
        if item.isAtrac9 { return [MediaSave(label: t("Save as WAV")) { self.saveCopies([item], toPng: false, toWave: true) }, plain] }
        return [plain]
    }

    final func saveCopies(_ items: [MediaItem], toPng: Bool, toWave: Bool) {
        if !isFree() || items.isEmpty { return }
        let names = target, output = AppHost.shared.output
        launch {
            let done = await self.perform(t(items.count, "Saving {0} file", "Saving {0} files", items.count)) { operation in
                let root = try names.reduce(output.open()) { try $0.folder(FileNames.clean($1)) }
                let places = FreePlaces(root)
                var saved: [StorageFile] = []
                let failed = try MediaJobs.forEach(items, operation, name: \.path) { item, part in saved.append(try MediaSaver.save(item, item.path, places, toPng: toPng, toWave: toWave, part)) }
                let text = items.count == 1 ? t("{0} was saved.", saved[0].name) : t(saved.count, "{0} file was saved.", "{0} files were saved.", saved.count)
                return MediaJobs.result(text, saved.count > MediaJobs.mostListed ? [root] : saved, failed: failed)
            }
            if done != nil && items == self.browser.chosen { self.browser.selectNone() }
        }
    }

    final func share(_ items: [MediaItem]) {
        if !isFree() || items.isEmpty { return }
        launch { if let files = await self.load(t("Reading the files"), kind: .work, work: { try MediaSaver.copyForShare(items, $0) }) { FileActions.share(files) } }
    }
}
