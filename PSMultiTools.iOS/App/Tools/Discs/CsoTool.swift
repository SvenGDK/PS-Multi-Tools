import SwiftUI

/// Compresses PSP disc images to CSO or ZSO and turns CSO, ZSO and DAX files back into ISO files. The chosen file decides about the direction.
@MainActor @Observable
final class CsoTool: DiscTool {
    struct Details {
        /// Nil for an image without compression.
        let format: CompressedIsoFormat?
        /// Size of the image without compression.
        let size: Int
        let kind: FileKind
    }

    let source = FileState()
    private(set) var details: Details?
    /// Format of the new file, nil for ISO.
    private(set) var format: CompressedIsoFormat? = .cso
    var level = CompressionJobs.defaultLevel
    var blockSize = CompressionJobs.blockSizes[0]
    private(set) var calls = 0

    override var page: AnyView { AnyView(CsoPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard isFree(), let file = files.onlyFiles.first else { return }
        source.set(file)
        readDetails()
    }

    func readDetails() {
        clearJob()
        details = nil
        guard let file = source.file else { return stopReading() }
        aim(isCompressed: CompressionJobs.isCompressed(file.name))
        read({ _ in try Self.detailsOf(file) }) { [self] result in
            switch result {
            case let .success(found):
                details = found
                aim(isCompressed: found.format != nil)
            case let .failure(error):
                // Only a compressed image has a header that can be damaged or unknown.
                aim(isCompressed: true)
                source.error = describe(error)
            }
        }
    }

    private func aim(isCompressed: Bool) { if isCompressed { format = nil } else if format == nil { format = .cso } }

    private nonisolated static func detailsOf(_ file: StorageFile) throws -> Details {
        let kind = FileInspector.identify(file)
        let head = try use(file.open()) { try $0.readUpTo(0, 32) }
        // The core cannot read JSO files and says so. Without this, the page would compress them once more.
        if !CompressedIsoSource.isCompressed(head) && !head.hasAt(0, "JISO") { return Details(format: nil, size: file.size, kind: kind) }
        return try use(CompressedIsoSource(source: file.open())) { Details(format: $0.format, size: $0.size, kind: kind) }
    }

    /// An image without compression is an ISO file already.
    var formats: [CompressedIsoFormat?] { details?.format != nil || format == nil ? [nil] + CompressionJobs.writableFormats : CompressionJobs.writableFormats }

    func choose(_ format: CompressedIsoFormat?) {
        self.format = format
        clearJob()
    }

    var actionText: String { format == nil ? t("Unpack") : details?.format == nil ? t("Compress") : t("Convert") }

    func convert() {
        start { [self] in
            guard let file = source.require() else {
                calls += 1
                return
            }
            let format = format, level = level, blockSize = blockSize
            guard let target = try await chooseName(CompressionJobs.outputName(file.name, format)) else { return }
            await write(t("Creating {0}", target)) { operation, folder in
                guard let format else { return try CompressionJobs.decompress(file, folder, target, operation) }
                return try CompressionJobs.compress(file, folder, target, format, level, blockSize, operation)
            }
        }
    }
}

private struct CsoPage: View {
    @Bindable var tool: CsoTool

    var body: some View {
        let enabled = !tool.isLocked
        ToolPage(tool) {
            AppCard {
                FileInput(t("Disc image"), tool.source, enabled: enabled, canClear: true) { _ in tool.readDetails() }.comesIntoView(on: tool.calls)
                if let details = tool.details { CsoFacts(details: details) }
                if tool.isReading { ReadingRow(t("Reading the file")) }
            }
            CardSection(t("Format")) {
                ChipChoice(selected: Binding { tool.format } set: { tool.choose($0) }, choices: tool.formats, enabled: enabled) { $0.map(CompressionJobs.formatLabel) ?? "ISO" }
            }
            if tool.format != nil {
                ExpandCard(t("Options"), summary: summary) {
                    ChoiceInput(t("Compression level"), selected: $tool.level, choices: Array(CompressionJobs.levels), enabled: enabled) { CompressionJobs.levelLabel($0) }
                    ChoiceInput(
                        t("Block size"), selected: $tool.blockSize, choices: CompressionJobs.blockSizes,
                        help: t("2 KB works with every emulator and the PSP. Larger blocks make the file smaller, but need a reader that supports them."), enabled: enabled
                    ) { CompressionJobs.blockSizeLabel($0) }
                }
            }
            SaveCard(tool.actionText, tool.format == nil ? .packageOpen : .combine, enabled: enabled && !tool.isReading) { tool.convert() }
        }
    }

    private var summary: String {
        let level = Texts.titled(t("Compression level"), CompressionJobs.levelLabel(tool.level))
        return Texts.listOf([level, Texts.titled(t("Block size"), CompressionJobs.blockSizeLabel(tool.blockSize))])
    }
}

/// What the chosen file is.
private struct CsoFacts: View {
    let details: CsoTool.Details

    var body: some View {
        if let format = details.format {
            FactRow(.circleCheck, format.label, detail: Texts.titled("ISO", ByteSize.format(details.size)), color: palette.ok)
        } else if details.kind == .unknown {
            FactRow(.triangleExclamationPoint, details.kind.label, color: palette.warn)
        } else if details.kind != .otherIso {
            // The label of the field says "Disc image" already.
            FactRow(.circleCheck, details.kind.label, color: palette.ok)
        }
    }
}
