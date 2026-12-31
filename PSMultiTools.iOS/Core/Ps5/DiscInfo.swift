import Foundation

/// Data of the disc in the drive of a PS5.
struct DiscInfo: Hashable {
    /// Where the console shows the game disc.
    static let remotePath = "/mnt/disc/bd/param.json"
    /// So many bytes are read in search of the object. In a damaged file every brace could start a new search up to the end of the file.
    private static let maxWork = 256 << 20
    private static let hexNumber = Pattern("0x[0-9a-f]+", ignoreCase: true)

    let masterDataId: String
    let role: String
    let number: String
    let total: String
    let masterVersion: String
    let pubToolsVersion: String
    let requiredSoftware: String

    /// The values for the page, without empty ones.
    func toRows() -> [DetailRow] {
        let details = Details()
        details.add(t("Master data ID"), masterDataId)
        details.add(t("Role"), role)
        details.add(t("Disc"), total.isEmpty ? number : t("{0} of {1}", number, total))
        details.add(t("Master version"), masterVersion)
        details.add(t("Publishing tools"), Self.versionText(pubToolsVersion))
        details.add(t("Required system software"), Self.versionText(requiredSoftware))
        return details.rows
    }

    /// Reads the file from the console. Fails when no PS5 disc is inserted.
    static func read(_ ftp: ConsoleFtp, _ operation: Operation) throws -> DiscInfo {
        guard let data = try ftp.read(remotePath, operation, maxSize: 4 << 20) else {
            throw UserException(t("There is no PS5 game disc in the drive, or the console has not read it yet."))
        }
        return try parse(data)
    }

    /// The file starts with binary data. The JSON object begins at the first brace that can be read.
    static func parse(_ data: [UInt8]) throws -> DiscInfo {
        var start = 0
        var work = 0
        while work < maxWork, let brace = data[start...].firstIndex(of: UInt8(ascii: "{")) {
            let end = endOfObject(data, brace)
            if let end, let info = objectOf(data, brace, end).flatMap(read) { return info }
            work += (end ?? data.count) - brace
            start = brace + 1
        }
        // Older dumps of the file have lost the opening brace, only its members are left.
        let member = data.indexOf(Array("\"disc\"".utf8))
        if member > 0 {
            let members = [UInt8(ascii: "{")] + data[member...]
            if let info = endOfObject(members, 0).flatMap({ objectOf(members, 0, $0) }).flatMap(read) { return info }
        }
        throw UserException(t("The disc has no readable disc information."))
    }

    private static func objectOf(_ data: [UInt8], _ start: Int, _ end: Int) -> JsonObject? { JsonText.objectOf(data.text(start, end - start)) }

    /// The end of the object that starts at this place. What follows behind it does not matter.
    private static func endOfObject(_ data: [UInt8], _ start: Int) -> Int? {
        data.withUnsafeBufferPointer { data in
            var depth = 0
            var isText = false
            var i = start
            while i < data.count {
                switch data[i] {
                case UInt8(ascii: "\""): isText.toggle()
                case UInt8(ascii: "\\"): if isText { i += 1 }
                case UInt8(ascii: "{"): if !isText { depth += 1 }
                case UInt8(ascii: "}"):
                    if !isText {
                        depth -= 1
                        if depth == 0 { return i + 1 }
                    }
                default: break
                }
                i += 1
            }
            return nil
        }
    }

    private static func read(_ root: JsonObject) -> DiscInfo? {
        guard let disc = root.list("disc").first else { return nil }
        func text(_ value: Json?) -> String {
            let text = value?.asText ?? ""
            return text == "true" || text == "false" ? "" : text
        }
        return DiscInfo(
            masterDataId: text(disc["masterDataId"]), role: text(disc["role"]), number: text(root["discNumber"]), total: text(root["discTotal"]),
            masterVersion: text(root["masterVersion"]), pubToolsVersion: text(root["pubtoolsVersion"]), requiredSoftware: text(root["requiredSystemSoftwareVersion"])
        )
    }

    /// "08.00 (0x0800000000000000)". Values with another format stay as they are.
    static func versionText(_ value: String) -> String {
        let version = hexNumber.matches(value) ? Ps5ParamInfo.firmwareText(value) : ""
        return version.isEmpty ? value : "\(version) (\(value))"
    }
}
