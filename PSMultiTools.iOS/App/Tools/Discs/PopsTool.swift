import SwiftUI

/// Converts PS1 disc images to VCD files for POPS on the PS2 and PSX, and back.
@MainActor @Observable
final class PopsTool: DiscTool {
    struct Details {
        let isVcd: Bool
        /// Number of tracks, 0 for a VCD file.
        let tracks: Int
        let sectors: Int
        let id: String?
    }

    /// The name that POPS needs on the PSX.
    static let psxName = "IMAGE0.VCD"

    let source = DiscSource()
    let name = NameState()
    /// The direction: a VCD file becomes BIN/CUE, everything else becomes a VCD file.
    private(set) var isVcd = false
    private(set) var details: Details?
    var gap = PopsGap.asOnDisc
    var patchesVideo = false
    var enablesCheats = false
    /// The user has started the conversion before all files were there.
    private var isWaiting = false

    override var page: AnyView { AnyView(PopsPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        let files = files.onlyFiles
        if isFree() && !files.isEmpty { choose(files) }
    }

    func choose(_ files: [StorageFile]) {
        let main = files.first { CueSheet.isSheet($0.name) } ?? files.first { PopsJobs.isVcd($0.name) } ?? files.min { $0.name.lowercased() < $1.name.lowercased() }
        guard let main else { return }
        source.set(main, files)
        isWaiting = false
        aim(isVcd: PopsJobs.isVcd(main.name))
        readDetails()
    }

    private func aim(isVcd: Bool) {
        self.isVcd = isVcd
        if let file = source.file { name.set(isVcd ? PopsJobs.cueName(file.name) : PopsJobs.vcdName(file.name)) }
    }

    func readDetails() {
        clearJob()
        details = nil
        guard let file = source.file else { return stopReading() }
        let near = source.near
        read({ try Self.detailsOf(file, near, $0) }) { [self] result in
            switch result {
            case let .success(found):
                details = found
                if found.isVcd != isVcd { aim(isVcd: found.isVcd) }
                if isWaiting { convert() }
            case let .failure(error):
                source.refuse(error)
            }
        }
    }

    private nonisolated static func detailsOf(_ file: StorageFile, _ near: Neighbours, _ operation: Operation) throws -> Details {
        if PopsJobs.isVcd(file.name) || FileInspector.identify(file) == .popsImage {
            return Details(isVcd: true, tracks: 0, sectors: 0, id: try DiscIds.find(file, near: near, operation: operation))
        }
        let sheet = try CueSheet.open(file, near: near)
        return Details(isVcd: false, tracks: sheet.tracks.count, sectors: sheet.sectorCount, id: try DiscIds.find(file, near: near, operation: operation))
    }

    func convert() {
        start { [self] in
            isWaiting = source.missing != nil
            guard let file = source.require(), let wanted = name.require(isVcd ? ".cue" : ".VCD") else { return }
            let near = source.near
            if isVcd {
                // The BIN file gets the name of the sheet, so both must be free.
                let target = try await chooseName(wanted, find: { try PopsJobs.existing($0, wanted).first }, free: { try PopsJobs.freeCueName($0, wanted) })
                guard let target else { return }
                await write(t("Creating {0}", target)) { operation, folder in try PopsJobs.extract(file, folder, target, operation) }
            } else {
                let options = PopsOptions(gapSeconds: gap.seconds, patchVideoMode: patchesVideo, enableCheats: enablesCheats)
                guard let target = try await chooseName(wanted) else { return }
                await write(t("Creating {0}", target)) { operation, folder in try PopsJobs.create(file, near, folder, target, options, operation) }
            }
        }
    }

    /// Changes between the name for the PSX and the one of the image.
    func switchName() { name.set(name.text == Self.psxName ? PopsJobs.vcdName(source.file?.name ?? Self.psxName) : Self.psxName) }
}

private struct PopsPage: View {
    @Bindable var tool: PopsTool

    var body: some View {
        let enabled = !tool.isLocked
        ToolPage(tool) {
            AppCard {
                DiscInput(
                    t("PS1 disc image"), tool.source, help: t("Disc images with one BIN file per track work too. The tracks are merged along the way."), enabled: enabled,
                    onFiles: tool.choose, onChange: tool.readDetails
                )
                if let details = tool.details {
                    let tracks = details.isVcd ? nil : t(details.tracks, "{0} track", "{0} tracks", details.tracks)
                    let facts = Texts.listOf([details.id, tracks, details.isVcd ? nil : Msf.format(details.sectors)])
                    FactRow(.arrowLeftRight, details.isVcd ? t("VCD to BIN/CUE") : t("BIN/CUE to VCD"), detail: facts)
                }
                if tool.isReading { ReadingRow(t("Reading the disc")) }
            }
            if !tool.isVcd { options(enabled) }
            SaveCard(t("Convert"), .arrowLeftRight, enabled: enabled && !tool.isReading) { tool.convert() } content: {
                let vcdHelp = t("POPS on the PSX and on a PS2 hard disk needs the name IMAGE0.VCD. POPStarter takes any name.")
                NameInput(tool.name, help: tool.isVcd ? t("The BIN file gets the same name.") : vcdHelp, enabled: enabled)
                if !tool.isVcd { Chip(PopsTool.psxName, isSelected: tool.name.text == PopsTool.psxName, enabled: enabled) { tool.switchName() } }
            }
        }
    }

    private func options(_ enabled: Bool) -> some View {
        ExpandCard(
            t("Options"),
            summary: Texts.listOf([Texts.titled(t("Start of the tracks"), tool.gap.label), tool.patchesVideo ? "vmode" : nil, tool.enablesCheats ? "trainer" : nil])
        ) {
            ChoiceInput(t("Start of the tracks"), selected: $tool.gap, choices: PopsGap.allCases, help: tool.gap.help, enabled: enabled, detail: { $0.help }) { $0.label }
            SwitchRow(
                t("Change the video mode to NTSC and move the picture (vmode)"), isOn: $tool.patchesVideo,
                help: t("For PAL games that show a shifted or black picture. Not every game can be changed. The log shows what was done."), enabled: enabled
            )
            SwitchRow(
                t("Enable cheats (trainer)"), isOn: $tool.enablesCheats, help: t("Opens a hidden test menu for saving. Only for SCES-00344, SCUS-94900 and SCPS-10031."),
                enabled: enabled
            )
        }
    }
}
