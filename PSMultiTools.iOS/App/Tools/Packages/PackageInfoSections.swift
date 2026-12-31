import SwiftUI

/// The parts of the page about a package.
enum InfoSection: CaseIterable {
    case details, files, pictures, sfo, json, trophies, changes, checksums
}

/// One line of the PARAM.SFO.
struct SfoLine {
    let key: String
    let value: String
    let meaning: String
    let size: String
}

/// Everything that the page reads of a package at first. This opens many small files, so it belongs on a worker thread.
struct PackageContent {
    /// The page shows so many bytes of a value that is no text.
    private static let mostData = 32
    private static let lineEnds = Pattern("\\s*[\\r\\n]+\\s*")

    let info: PackageInfo
    let kind: FileKind
    /// The chosen file or folder.
    let entry: StorageEntry
    /// The package with all of its parts, nil for a folder.
    let chosen: ChosenPackage?
    let changes: [VersionNote]
    let pictures: [PackagePicture]
    /// Nil when there are no files that the app can save.
    let files: SortedFiles?
    let parameters: [SfoLine]
    let lines: [String]
    /// Music in ATRAC9. iOS and this app have no decoder for the ATRAC3 files of older consoles.
    let music: PackageFile?
    let hasTrophies: Bool

    init(_ info: PackageInfo, _ kind: FileKind, _ entry: StorageEntry, _ chosen: ChosenPackage?) throws {
        self.info = info
        self.kind = kind
        self.entry = entry
        self.chosen = chosen
        changes = try info.readChanges()
        pictures = info.pictures().map { file in PackagePicture(name: file.name, size: file.size) { try info.readPicture(file.name) } }
        files = info.files.isEmpty || !info.canSaveFiles ? nil : SortedFiles(info.files.filter { !$0.isFolder }.map { ListedFile(path: $0.name, size: $0.size, isEncrypted: $0.isEncrypted) })
        parameters = info.sfo.map(Self.linesOf) ?? []
        lines = info.json?.lines() ?? []
        music = info.sound().flatMap { $0.name.hasSuffixIgnoreCase(".at9") && !$0.isEncrypted ? $0 : nil }
        hasTrophies = info.files.contains { [".trp", ".ucp"].contains(FileNames.ending($0.name)) && $0.name.containsIgnoreCase("trop") }
    }

    private static func linesOf(_ sfo: SfoFile) -> [SfoLine] {
        let console = SfoKeys.consoleOf(sfo)
        return sfo.entries.map { entry in
            let value = entry.isNumber ? "\(entry.number) (0x\(String(entry.number, radix: 16).uppercased()))"
                : entry.isData ? Array(entry.data.prefix(mostData)).toHex().uppercased()
                : lineEnds.replace(entry.text, with: " ")
            let known = SfoKeys.find(entry.key, console)?.label ?? ""
            let described = SfoKeys.describe(entry, sfo)
            let meaning = described == entry.text ? "" : described
            let explained = known.isEmpty || meaning.isEmpty ? known + meaning : Texts.titled(known, meaning)
            return SfoLine(key: entry.key, value: value, meaning: explained, size: Texts.titled(t("Bytes"), "\(entry.length) / \(entry.maxLength)"))
        }
    }
}

/// An open package with what the page shows of it.
@MainActor @Observable
final class OpenedPackage {
    @ObservationIgnored let content: PackageContent
    @ObservationIgnored let files: PackageFileList?
    @ObservationIgnored let sections: [InfoSection]

    var section = InfoSection.details
    var icon: [UInt8]?
    var background: [UInt8]?
    /// Nil until the user opens the section.
    var trophies: [TrophySet]?
    var checksums: [DetailRow] = []
    /// The checksum that the user compares with.
    var expected = ""

    init(_ content: PackageContent) {
        self.content = content
        files = content.files.map { PackageFileList($0) }
        sections = InfoSection.allCases.filter {
            switch $0 {
            case .details: true
            case .files: content.files != nil
            case .pictures: !content.pictures.isEmpty
            case .sfo: !content.parameters.isEmpty
            case .json: !content.lines.isEmpty
            case .trophies: content.hasTrophies
            case .changes: !content.changes.isEmpty
            case .checksums: content.chosen != nil
            }
        }
    }

    var info: PackageInfo { content.info }

    var chosen: ChosenPackage? { content.chosen }

    /// What another tool gets to open the same package.
    var entries: [StorageEntry] { chosen?.entries ?? [content.entry] }

    /// A warning, or the reason why the page shows no files.
    var notice: String? { info.warning ?? (info.files.isEmpty ? info.filesProblem : nil) }

    /// Name of the folder for files from this package.
    var folderName: String { folderNameOf(content.entry.name) }

    /// The place of the background in the list of pictures.
    var backgroundIndex: Int? {
        let names = info.console == .ps5 ? ["pic0", "pic1", "pic2"] : ["pic1", "pic0", "pic2"]
        return names.lazy.compactMap { name in self.content.pictures.firstIndex { FileNames.stem($0.shortName).equalsIgnoreCase(name) } }.first
    }

    var chosenFiles: [PackageFile] { (files?.chosen ?? []).compactMap { info.find($0.path) } }

    /// The word for a section, with the number of its rows.
    func nameOf(_ section: InfoSection) -> String {
        switch section {
        case .details: t("Details")
        case .files: countedName(t("Files"), files?.files.count ?? 0)
        case .pictures: countedName(t("Pictures"), content.pictures.count)
        case .sfo: "PARAM.SFO"
        case .json: "param.json"
        case .trophies: t("Trophies")
        case .changes: t("Changes")
        case .checksums: t("Checksums")
        }
    }
}

/// Large picture, title and the most important facts.
struct PackageHead: View {
    let opened: OpenedPackage
    /// Nil when the package has no music for the app.
    let isPlaying: Bool?
    let onMusic: () -> Void
    let onPicture: () -> Void

    var body: some View {
        DecodedPicture(opened.background, size: 1600) { picture in
            VStack(alignment: .leading, spacing: 0) {
                if let picture { BackgroundPicture(picture: picture, onTap: onPicture) }
                // The icon stands on the lower end of the picture.
                facts.padding(16).padding(.top, picture == nil ? 0 : -72)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardFrame()
        }
    }

    private var facts: some View {
        let info = opened.info
        let ids = [info.titleId, info.contentId].filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 14) {
                PackageIcon(opened.icon, .package, size: 84)
                Spacer(minLength: 0)
                if let isPlaying { IconAction(isPlaying ? .square : .volume2, t("Play or stop the music"), tint: palette.accentText, action: onMusic).background(.thinMaterial, in: .circle) }
            }
            Text(Texts.inOrder(info.title))
                .font(.title2.weight(.semibold))
                .foregroundStyle(palette.fg)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Tags([info.consoleName, t(info.kind), t(info.format), t(info.region), opened.chosen.map(describeParts) ?? ""])
            if !ids.isEmpty { Hint(ids.joined(separator: "\n")).textSelection(.enabled) }
        }
    }
}

/// The background of a game. Its lower end fades into the card, because the icon stands there.
private struct BackgroundPicture: View {
    let picture: CGImage
    let onTap: () -> Void
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        Button(action: onTap) {
            BannerLayout(mostHeight: height == .compact ? 110 : 260) { Color.clear }
                .overlay { Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill() }
                .clipped()
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.4), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t("Background"))
    }
}

/// As wide as the card, with a height that suits the width.
private struct BannerLayout: Layout {
    let mostHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: min(max(width * 0.42, 96), mostHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.forEach { $0.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

/// Names with their values beside or below them, as the width allows. A long press selects a value.
struct PackageFacts: View {
    let rows: [DetailRow]
    /// Letters of the same width, for checksums.
    var isCode = false
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Group {
                    if width >= 380 {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Hint(row.label).frame(width: width * 0.36 - 12, alignment: .leading)
                            value(row)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.label).font(.caption).foregroundStyle(palette.fgMuted)
                            value(row)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        // The lower limit keeps the rows from changing the width that they depend on.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder
    private func value(_ row: DetailRow) -> some View {
        if isCode {
            CodeText(row.value, color: palette.fg)
        } else {
            Text(Texts.inOrder(row.value))
                .font(.subheadline)
                .foregroundStyle(palette.fg)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The rows of the open section.
struct InfoRows: View {
    let tool: PackageInfoTool
    let opened: OpenedPackage

    var body: some View {
        switch opened.section {
        case .details:
            CardSection(t("All details")) { PackageFacts(rows: opened.info.details) } actions: { CopyAction { textOf(opened.info.details) } }
        case .files: if let list = opened.files { FileSection(tool: tool, opened: opened, list: list) }
        case .pictures: PictureSection(tool: tool, opened: opened)
        case .sfo: SfoSection(tool: tool, opened: opened)
        case .json: JsonLines(text: opened.info.json ?? "", lines: opened.content.lines, enabled: !tool.isBusy) { tool.saveJson(opened) }
        case .trophies: TrophySection(opened: opened)
        case .changes:
            ForEach(Array(opened.content.changes.enumerated()), id: \.offset) { _, note in
                CardSection(t("Version {0}", note.version)) {
                    Text(Texts.inOrder(note.text)).font(.subheadline).foregroundStyle(palette.fgDim).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, Metrics.gap)
            }
        case .checksums: ChecksumSection(tool: tool, opened: opened)
        }
    }
}

/// Details as text for the clipboard.
private func textOf(_ rows: [DetailRow]) -> String { rows.map { Texts.titled($0.label, $0.value) }.joined(separator: "\n") }

/// A sentence with a button beside it, or below it when there is not enough room.
private struct SectionHead<Action: View>: View {
    let text: String
    @ViewBuilder let action: Action

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Hint(text).frame(minWidth: 130, maxWidth: .infinity, alignment: .leading)
                action
            }
            VStack(alignment: .leading, spacing: 8) {
                Hint(text)
                action
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FileSection: View {
    let tool: PackageInfoTool
    let opened: OpenedPackage
    let list: PackageFileList

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHead(text: Texts.listOf([Counts.files(list.files.count), ByteSize.format(list.size)])) {
                SecondaryButton(t("Save all"), icon: .save, enabled: !tool.isBusy) { tool.save(opened, opened.info.files) }
            }
            if let problem = opened.info.filesProblem { Hint(problem) }
        }
        .padding(.bottom, Metrics.gap)
        PackageFileRows(list: list, enabled: !tool.isBusy)
    }
}

private struct PictureSection: View {
    private static let columns = 2
    let tool: PackageInfoTool
    let opened: OpenedPackage

    var body: some View {
        let pictures = opened.content.pictures
        SectionHead(text: t("Tap a picture to see it in full size.")) {
            SecondaryButton(t("Save pictures"), icon: .save, enabled: !tool.isBusy) { tool.saveAllPictures(opened) }
        }
        .padding(.bottom, Metrics.gap)
        ForEach(Array(stride(from: 0, to: pictures.count, by: Self.columns)), id: \.self) { start in
            HStack(alignment: .top, spacing: Metrics.gap) {
                ForEach(start..<start + Self.columns, id: \.self) { i in
                    if i < pictures.count { PictureTile(picture: pictures[i]) { tool.picture = i } } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
            .padding(.bottom, Metrics.gap)
        }
    }
}

private struct PictureTile: View {
    let picture: PackagePicture
    let action: () -> Void
    @State private var loaded = LoadedPicture.loading

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                palette.bgSunken
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        switch loaded {
                        case .loading: ProgressView()
                        case .unreadable: IconView(.image, size: 28).foregroundStyle(palette.fgMuted)
                        case let .ready(image, _): Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                        }
                    }
                    .clipShape(.rect(cornerRadius: Metrics.controlCorner))
                VStack(alignment: .leading, spacing: 1) {
                    Text(Texts.inOrder(picture.name)).font(.subheadline).foregroundStyle(palette.fg).lineLimit(2).truncationMode(.head)
                    Hint(facts)
                }
                .multilineTextAlignment(.leading)
                .padding(EdgeInsets(top: 0, leading: 4, bottom: 6, trailing: 4))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .task(id: picture.id) { loaded = await LoadedPicture.load(picture, 640) }
    }

    private var facts: String {
        // A size does not break between number and unit.
        let size = ByteSize.format(picture.size).replacingOccurrences(of: " ", with: "\u{A0}")
        return switch loaded {
        case .loading: size
        case .unreadable: t("Not readable")
        case let .ready(_, real): Texts.listOf([t("{0} x {1} pixels", real.width, real.height), size])
        }
    }
}

private struct SfoSection: View {
    let tool: PackageInfoTool
    let opened: OpenedPackage

    var body: some View {
        let lines = opened.content.parameters
        HStack(spacing: 8) {
            SecondaryButton(t("Save PARAM.SFO"), icon: .save, enabled: !tool.isBusy) { tool.saveSfo(opened) }
            Spacer(minLength: 0)
            CopyAction { lines.map { "\($0.key) = \($0.value)" }.joined(separator: "\n") }
        }
        .padding(.bottom, 8)
        ForEach(lines.indices, id: \.self) { i in SfoRowView(line: lines[i]).cardPart(isFirst: i == 0, isLast: i == lines.count - 1) }
    }
}

private struct SfoRowView: View {
    let line: SfoLine

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(line.key).font(.caption.weight(.medium)).foregroundStyle(palette.fgMuted).frame(maxWidth: .infinity, alignment: .leading)
                Text(Texts.inOrder(line.size)).font(.caption2).foregroundStyle(palette.fgMuted)
            }
            Text(Texts.inOrder(line.value)).font(.subheadline).foregroundStyle(palette.fg)
            if !line.meaning.isEmpty { Hint(line.meaning) }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}

/// The text of a param.json with buttons to save and copy it.
struct JsonLines: View {
    let text: String
    let lines: [String]
    let enabled: Bool
    let onSave: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            SecondaryButton(t("Save param.json"), icon: .save, enabled: enabled, action: onSave)
            Spacer(minLength: 0)
            CopyAction { text }
        }
        .padding(.bottom, 8)
        ForEach(lines.indices, id: \.self) { i in CodeLine(text: lines[i], isFirst: i == 0, isLast: i == lines.count - 1) }
    }
}

/// One line of a text. All lines together look like one card.
private struct CodeLine: View {
    let text: String
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        let top = isFirst ? Metrics.corner : 0, bottom = isLast ? Metrics.corner : 0
        CodeText(text.nilIfEmpty ?? " ", color: palette.fg)
            .padding(EdgeInsets(top: isFirst ? 12 : 1, leading: 14, bottom: isLast ? 12 : 1, trailing: 14))
            .background(palette.bgCard, in: UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top))
    }
}

private struct TrophySection: View {
    let opened: OpenedPackage

    var body: some View {
        Group {
            if let sets = opened.trophies {
                if sets.isEmpty { InfoNotice(t("The trophy files cannot be read. They are encrypted or damaged.")) }
                ForEach(Array(sets.enumerated()), id: \.offset) { _, set in
                    TrophySetCard(set: set).padding(.bottom, 8)
                    ForEach(Array(set.trophies.enumerated()), id: \.offset) { i, trophy in
                        TrophyRow(trophy: trophy).cardPart(isFirst: i == 0, isLast: i == set.trophies.count - 1).padding(.bottom, i == set.trophies.count - 1 ? Metrics.gap : 0)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(24)
            }
        }
    }
}

private struct TrophySetCard: View {
    let set: TrophySet

    var body: some View {
        AppCard {
            HStack(spacing: 14) {
                PackageIcon(self.set.icon, .star, size: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Heading(self.set.title.nilIfEmpty ?? t("Trophies"))
                    Hint(Texts.listOf([
                        self.set.id, self.set.version.isEmpty ? nil : t("version {0}", self.set.version),
                        t(self.set.trophies.count, "{0} trophy", "{0} trophies", self.set.trophies.count),
                    ]))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let problem = self.set.problem {
                Hint(problem)
            } else {
                Tags([
                    t("Platinum: {0}", self.set.count(.platinum)), t("Gold: {0}", self.set.count(.gold)),
                    t("Silver: {0}", self.set.count(.silver)), t("Bronze: {0}", self.set.count(.bronze)),
                ])
            }
        }
    }
}

private struct TrophyRow: View {
    let trophy: Trophy

    var body: some View {
        HStack(spacing: 12) {
            GameIcon(trophy.picture, .star, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(Texts.inOrder(trophy.name.nilIfEmpty ?? t("Trophy {0}", trophy.id))).font(.subheadline.weight(.semibold)).foregroundStyle(palette.fg)
                if !trophy.detail.isEmpty { Hint(trophy.detail) }
                let tags = Texts.listOf([trophy.grade.label, trophy.isHidden ? t("Hidden") : nil])
                if !tags.isEmpty { Text(tags).font(.caption2.weight(.medium)).foregroundStyle(palette.accentText) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }
}

private struct ChecksumSection: View {
    let tool: PackageInfoTool
    @Bindable var opened: OpenedPackage

    var body: some View {
        CardSection(t("Checksums"), help: t("Reads the complete file. Packages of PS3, PSP and PS Vita are also compared with the checksum at their end.")) {
            if let chosen = opened.chosen, chosen.parts.count > 1 { Hint(chosen.problem == nil ? t("The app reads the parts as one file.") : t("The app only reads the first part.")) }
            if opened.checksums.isEmpty {
                PrimaryButton(t("Calculate"), icon: .hash, enabled: !tool.isBusy, isWide: true) { tool.calculate(opened) }
            } else {
                PackageFacts(rows: opened.checksums, isCode: true)
                TextInput(t("Compare with"), text: $opened.expected, placeholder: t("Paste a CRC-32, MD5, SHA-1 or SHA-256 value"), isCode: true, lines: 2) {
                    PasteAction($opened.expected)
                }
                let wanted = String(opened.expected.filter { !$0.isWhitespace })
                if !wanted.isEmpty {
                    let isMatch = opened.checksums.contains { $0.value.equalsIgnoreCase(wanted) }
                    HStack(spacing: 8) {
                        IconView(isMatch ? .circleCheck : .circleX, size: 20).foregroundStyle(isMatch ? palette.ok : palette.bad)
                        Text(isMatch ? t("The checksum matches.") : t("The checksum does not match.")).font(.subheadline).foregroundStyle(palette.fg)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } actions: { if !opened.checksums.isEmpty { CopyAction { textOf(opened.checksums) } } }
    }
}
