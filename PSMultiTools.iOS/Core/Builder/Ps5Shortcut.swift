import Foundation

/// Turns any picture that the device can read into a PNG file with an exact size. It fills the size and cuts off what stands out.
protocol PictureConverter {
    func toPng(_ picture: [UInt8], _ width: Int, _ height: Int) throws -> [UInt8]
}

/// An app for the home screen of the PS5 without a program of its own: it opens a web page, a page of the system or a homebrew app.
final class Ps5Shortcut {
    static let defaultContentId = "IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX"
    static let iconSize = 512
    static let backgroundWidth = 3840
    static let backgroundHeight = 2160
    private static let anyFirmware = "0x0000000000000000"
    private static let mediaCategory = 65536
    private static let mostMusic = 64 << 20

    private static let countries = "US AE AR AT AU BE BG BH BO BR CA CH CL CN CO CR CY CZ DE DK EC ES FI FR GB GR GT HK HN HR HU ID IE IL IN IS IT JP KR KW LB LU MT MX MY "
        + "NI NL NO NZ OM PA PE PL PT PY QA RO RU SA SE SG SI SK SV TH TR TW UA UY ZA default"
    private static let languages = "ar-AE cs-CZ da-DK de-DE defaultLanguage el-GR en-GB en-US es-419 es-ES fi-FI fr-CA fr-FR hu-HU id-ID it-IT ja-JP ko-KR nl-NL no-NO "
        + "pl-PL pt-BR pt-PT ro-RO ru-RU sv-SE th-TH tr-TR vi-VN zh-Hans zh-Hant"

    private static let contentIdPattern = Pattern("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")
    private static let versionPattern = Pattern("[0-9]{2}\\.[0-9]{3}\\.[0-9]{3}")
    private static let hexPattern = Pattern("0x([0-9A-Fa-f]{1,16})")
    private static let firmwarePattern = Pattern("([0-9]{1,2})\\.([0-9]{2})")
    private static let linkPattern = Pattern("[A-Za-z][A-Za-z0-9+.-]*:\\S+")

    /// Name on the home screen, for all languages.
    var title = t("No title")

    /// Address that the console opens, for example "https://example.org" or "pssettings:play?function=debug_settings".
    var link = ""

    /// Shows the app below Media instead of Games.
    var isMedia = false

    var contentId = defaultContentId

    /// Nine characters of the content ID.
    var titleId: String { Ps5ParamInfo.titleIdOf(contentId) }

    /// Version as "01.000.000".
    var version = "01.000.000"

    /// Lowest firmware as 16 digits after "0x", see ``parseFirmware(_:)``. Only zeros mean any firmware.
    var requiredFirmware = anyFirmware

    /// The console keeps the data of the web page.
    var usesHttpCache = false

    /// More power for the web page.
    var isTwinTurbo = false

    /// Picture for the icon in any format, nil for none.
    var icon: [UInt8]?

    /// Picture for the background in any format, nil for none.
    var background: [UInt8]?

    /// AT9 file that plays on the home screen, nil for none.
    var music: StorageFile?

    /// Builds the package as `name` in `folder`.
    func build(_ folder: StorageFolder, _ name: String, _ converter: PictureConverter, _ operation: Operation) throws -> Ps5BuildResult {
        try build(folder, name, Ps5PackageOptions(), converter, operation, PackageRsa.encrypt)
    }

    func build(
        _ folder: StorageFolder, _ name: String, _ options: Ps5PackageOptions, _ converter: PictureConverter, _ operation: Operation, _ encrypt: @escaping Encrypt
    ) throws -> Ps5BuildResult {
        try Ps5PackageBuilder.build(Ps5AppFiles(tree: try createFiles(converter, operation)), folder, name, options, operation, encrypt: encrypt)
    }

    /// The content of the package.
    func createFiles(_ converter: PictureConverter, _ operation: Operation) throws -> SourceTree {
        try operation.begin(t("Reading the files"))
        if title.isBlank { throw UserException(t("Enter a title.")) }
        if let problem = Self.checkLink(link) ?? Self.checkContentId(contentId) ?? Self.checkVersion(version) { throw UserException(problem) }
        var files: [SourceFile] = []
        func add(_ path: String, _ data: [UInt8]) { files.append(SourceFile(path: path, data: data)) }
        add("manifest.json", ExactJson.write(.object(createManifest()), indent: "  ").utf8Bytes)
        if let icon { add("sce_sys/icon0.png", try Self.convert(icon, Self.iconSize, Self.iconSize, true, converter)) }
        try operation.throwIfCancelled()
        add("sce_sys/param.json", ExactJson.write(.object(createParam()), indent: "  ").utf8Bytes)
        if let background { add("sce_sys/pic0.png", try Self.convert(background, Self.backgroundWidth, Self.backgroundHeight, false, converter)) }
        try operation.throwIfCancelled()
        if let music { add("sce_sys/snd0.at9", try Self.readMusic(music)) }
        return SourceTree(folders: [SourceTree.systemFolder], files: files)
    }

    private func createParam() -> JsonObject {
        let ages = Self.countries.split(separator: " ").map { (String($0), Json.number(0)) }
        let names = Self.languages.split(separator: " ").map { language -> (String, Json) in
            (String(language), language == "defaultLanguage" ? .text("en-US") : .object(["titleName": .text(title)]))
        }
        let parts = Self.partsOf(version)
        var param = JsonObject()
        param["ageLevel"] = .object(JsonObject(ages))
        param["applicationCategoryType"] = .number(isMedia ? Self.mediaCategory : 0)
        param["applicationDrmType"] = .text("free")
        for name in ["attribute", "attribute2", "attribute3"] { param[name] = .number(0) }
        param["conceptId"] = .text("99999")
        param["contentBadgeType"] = .number(0)
        param["contentId"] = .text(contentId)
        param["contentVersion"] = .text(version)
        param["downloadDataSize"] = .number(0)
        param["deeplinkUri"] = .text(link)
        param["localizedParameters"] = .object(JsonObject(names))
        param["masterVersion"] = .text(Self.twoDigits(parts[0]) + "." + Self.twoDigits(parts[1] % 100))
        param["requiredSystemSoftwareVersion"] = .text(requiredFirmware)
        param["titleId"] = .text(titleId)
        return param
    }

    private func createManifest() -> JsonObject {
        let plain = Self.partsOf(version).map(String.init).joined(separator: ".")
        var manifest = JsonObject()
        manifest["applicationData"] = .object(["branchType": .text("release")])
        manifest["applicationName"] = .text(title)
        manifest["applicationVersion"] = .text(plain + "+000")
        manifest["bootAnimation"] = .text("default")
        manifest["commitHash"] = .text("")
        manifest["enableHttpCache"] = .bool(usesHttpCache)
        manifest["repositoryUrl"] = .text("")
        manifest["reactNativePlaystationVersion"] = .text(plain + "-000.0")
        manifest["titleId"] = .text(titleId)
        manifest["twinTurbo"] = .bool(isTwinTurbo)
        return manifest
    }

    /// A picture as PNG. It only gets another size when the size has to be exact or when the shape is another one.
    private static func convert(_ picture: [UInt8], _ width: Int, _ height: Int, _ isExact: Bool, _ converter: PictureConverter) throws -> [UInt8] {
        let size = try Pictures.sizeOf(picture)
        let fits = isExact ? size.width == width && size.height == height : size.width * height == size.height * width
        if !fits { return try converter.toPng(picture, width, height) }
        return Pictures.isPng(picture) ? picture : try converter.toPng(picture, size.width, size.height)
    }

    private static func readMusic(_ file: StorageFile) throws -> [UInt8] {
        if try !SoundInfo.read(file).isAtrac9 { throw UserException(t("{0} is not an AT9 file. Convert it first.", file.name)) }
        return try file.readAll(maxSize: mostMusic)
    }

    /// The reason why an app cannot have this content ID, nil for a right one.
    static func checkContentId(_ id: String) -> String? { contentIdPattern.matches(id) ? nil : t("Enter a content ID such as IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX.") }

    static func checkVersion(_ version: String) -> String? { versionPattern.matches(version) ? nil : t("Enter a version such as 01.000.000.") }

    /// The reason why the console cannot open this link, nil for a right one.
    static func checkLink(_ link: String) -> String? {
        if link.isEmpty { return t("Enter the address that the app opens.") }
        if !link.contains(where: \.isWhitespace) && linkPattern.matches(link) { return nil }
        return t("Enter an address that starts with its scheme, for example https://example.org or pssettings:play?function=debug_settings.")
    }

    /// A new content ID. Two apps with the same one cannot be on a console at the same time. The numbers from 10000 on are free: the PS4 uses the ones from 20000
    /// on for its own apps, and the PS5 the ones from 40000 on.
    static func newContentId() -> String {
        var random = SystemRandomNumberGenerator()
        return newContentId(random: &random)
    }

    static func newContentId(random: inout some RandomNumberGenerator) -> String {
        let signs = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        let number = Int.random(in: 10_000..<20_000, using: &random)
        return "IV9999-NPXS\(number)_00-" + String((0..<16).map { _ in signs[Int.random(in: 0..<signs.count, using: &random)] })
    }

    /// Accepts "09.00", "9.00" and "0x0900000000000000".
    /// - Returns: The form for param.json, or nil when the text is no firmware version.
    static func parseFirmware(_ text: String) -> String? {
        let version = text.trim()
        if version.isEmpty { return anyFirmware }
        if let match = hexPattern.matchEntire(version) { return "0x" + match[1].padEnd(16, "0").uppercased() }
        guard let match = firmwarePattern.matchEntire(version) else { return nil }
        return "0x" + match[1].padStart(2, "0") + match[2] + "000000000000"
    }

    /// Address that starts a program with the payload websrv on the console.
    /// - Parameter path: Program on the console, for example "/data/homebrew/App/app.elf".
    static func homebrewLink(_ path: String, _ arguments: String) -> String {
        let folder = path.contains("/") ? path.substringBeforeLast("/").nilIfEmpty ?? "/" : String(path.prefix(1))
        let values = ([path] + arguments.split(separator: " ").map(String.init)).map(encode).joined(separator: "+")
        return "http://127.0.0.1:8080/hbldr?pipe=0&daemon=1&path=" + encode(path) + "&args=" + values + "&cwd=" + encode(folder)
    }

    /// Letters, digits, -._~ and / stay.
    private static func encode(_ text: String) -> String {
        let plain = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/".utf8)
        return text.utf8.map { plain.contains($0) ? String(UnicodeScalar($0)) : "%" + hex(Int($0), digits: 2) }.joined()
    }

    private static func partsOf(_ version: String) -> [Int] { version.split(separator: ".").map { Int($0) ?? 0 } }

    private static func twoDigits(_ number: Int) -> String { String(number).padStart(2, "0") }
}
