import SwiftUI

/// The kinds of firmware files, each with its reader and its one option.
enum Firmware {
    case ps3

    /// A decrypted update, or a downloaded one with its two encrypted files.
    case ps4AndPs5

    var isOptionOn: Bool { self == .ps3 }

    var label: String {
        switch self {
        case .ps3: t("Firmware file")
        case .ps4AndPs5: t("PUP update file")
        }
    }

    var option: String {
        switch self {
        case .ps3: t("Unpack the TAR archives inside too")
        case .ps4AndPs5: t("Also write the block tables")
        }
    }

    var optionHelp: String {
        switch self {
        case .ps3: t("The packages of the firmware, such as CORE_OS_PACKAGE.pkg, are in update_files.tar.")
        case .ps4AndPs5: t("The tables contain the checksums of the blocks. Only needed to study firmware.")
        }
    }

    /// What the file is and how much it contains. Fails for other files.
    func contentOf(_ file: StorageFile) throws -> String {
        switch self {
        case .ps3: try Ps3PupExtractor.describe(file)
        case .ps4AndPs5: try PupExtractor.describe(file)
        }
    }

    func folderName(_ file: String) -> String {
        switch self {
        case .ps3: FileNames.stem(file)
        case .ps4AndPs5: PupExtractor.folderName(file)
        }
    }

    func extract(_ file: StorageFile, _ folder: StorageFolder, _ withOption: Bool, _ operation: Operation) throws -> Outcome {
        switch self {
        case .ps3: try Ps3PupExtractor.extract(file, folder, withOption, operation)
        case .ps4AndPs5: try PupExtractor.extract(file, folder, withOption, operation)
        }
    }
}

/// Writes the parts of a firmware file into a new folder.
@MainActor @Observable
final class FirmwareTool: Tool {
    @ObservationIgnored let firmware: Firmware
    let input = FileState()
    /// What the chosen file is, "" until it was read.
    private(set) var details = ""
    var isOptionOn: Bool

    init(_ info: ToolInfo, _ firmware: Firmware) {
        self.firmware = firmware
        isOptionOn = firmware.isOptionOn
        super.init(info)
    }

    override var page: AnyView { AnyView(FirmwarePage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard isFree(), let file = files.onlyFiles.first else { return }
        input.set(file)
        read(file)
    }

    func read(_ file: StorageFile) {
        details = ""
        clearResult()
        let firmware = firmware
        Task {
            let content = await inBackground { Result { try firmware.contentOf(file) } }
            if input.file !== file { return }
            switch content {
            case let .success(text): details = text
            case let .failure(error): input.error = describe(error)
            }
        }
    }

    func extract() {
        guard isFree(), let file = input.require() else { return }
        let firmware = firmware, withOption = isOptionOn, output = AppHost.shared.output
        // The result shows the same reason below the button.
        input.error = nil
        launch {
            await self.perform(t("Unpacking {0}", file.name)) { operation in
                let folder = try output.open()
                let name = try folder.uniqueName(FileNames.clean(firmware.folderName(file.name)), isFolder: true)
                return ToolResult(try folder.fill(name) { try firmware.extract(file, $0, withOption, operation) })
            }
        }
    }
}

private struct FirmwarePage: View {
    @Bindable var tool: FirmwareTool

    var body: some View {
        ToolPage(tool) {
            AppCard {
                FileInput(tool.firmware.label, tool.input, enabled: !tool.isBusy) { if let file = $0 { tool.read(file) } }
                if !tool.details.isEmpty { DetailList(rows: [DetailRow(label: t("Content"), value: tool.details)]) }
            }
            AppCard {
                SwitchRow(tool.firmware.option, isOn: $tool.isOptionOn, help: tool.firmware.optionHelp, enabled: !tool.isBusy)
                OutputRow(enabled: !tool.isBusy)
            }
            PrimaryButton(t("Unpack"), icon: .archiveArrowDown, enabled: !tool.isBusy, isWide: true) { tool.extract() }
        }
    }
}
