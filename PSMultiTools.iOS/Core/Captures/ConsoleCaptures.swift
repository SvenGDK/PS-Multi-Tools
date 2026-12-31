import Foundation

/// A screenshot or video on a PS4 or PS5.
struct Capture: Hashable {
    let path: String
    let size: Int
    /// "" when the path names no game.
    let titleId: String
    /// The console names its files after its own clock. This is the same time of day on this device.
    let taken: Date
    let isVideo: Bool

    var name: String { path.substringAfterLast("/") }

    /// True for the HDR screenshots of the PS5. They are JPEG XR files, which most programs cannot open.
    var isHdr: Bool { FileNames.ending(name) == ".jxr" }
}

/// What a copy has done.
struct CaptureCopy {
    /// The new files and the ones that were in the folder already.
    let files: [StorageFile]
    let copied: Int
    let existing: Int
    let failures: [FtpFailure]
}

/// The screenshots and videos that a PS4 or PS5 keeps in /user/av_contents: photo/NPXS40087/PPSA01234/0ff/20260131_201500_00526534.jxr.
/// The folder "thumbnails" next to them has a small picture of each.
enum ConsoleCaptures {
    private static let root = "/user/av_contents"
    private static let largestPreview = 8 << 20
    private static let largestPicture = 256 << 20
    private static let pictures: Set<String> = [".jpg", ".jpeg", ".png", ".jxr", ".avif"]
    private static let videos: Set<String> = [".mp4", ".webm", ".m4v", ".mov"]
    private static let titleId = Pattern("(?!NPXS)[A-Z]{4}[0-9]{5}")

    /// All screenshots and videos, the newest first.
    static func list(_ ftp: ConsoleFtp, _ operation: Operation) throws -> [Capture] {
        try operation.begin(t("Looking for screenshots and videos"))
        var captures: [Capture] = []
        for (folder, isVideo, endings) in [("photo", false, pictures), ("video", true, videos)] {
            if try !ftp.exists("\(root)/\(folder)", operation) { continue }
            for entry in try ftp.listTree("\(root)/\(folder)", operation) where !entry.isFolder && endings.contains(FileNames.ending(entry.name)) {
                captures.append(Capture(path: entry.path, size: entry.size, titleId: titleIdOf(entry.path), taken: timeOf(entry), isVideo: isVideo))
            }
        }
        return captures.sorted { $0.taken == $1.taken ? $0.name > $1.name : $0.taken > $1.taken }
    }

    /// The names of games from the data that the console keeps for its home screen. IDs without a name are left out.
    static func names(_ ftp: ConsoleFtp, _ titleIds: [String], _ operation: Operation) throws -> [String: String] {
        var names: [String: String] = [:]
        for id in titleIds.distinct() where !id.isEmpty {
            let folder = "/user/appmeta/\(id)"
            do {
                var name: String?
                if let data = try ftp.read("\(folder)/param.json", operation) {
                    name = try Ps5ParamInfo.parse(data.text()).title
                } else if let data = try ftp.read("\(folder)/param.sfo", operation) {
                    name = SfoFile.tryParse(data)?.text("TITLE")
                }
                if let name = name?.nilIfBlank { names[id] = name.lines().joined(separator: " ").trim() }
            } catch let error as UserException {
                // The page shows the ID instead of the name.
                operation.log(error.message)
            }
        }
        return names
    }

    /// A small picture of a capture as the console has it, or nil when there is none.
    static func preview(_ ftp: ConsoleFtp, _ capture: Capture, _ operation: Operation) throws -> [UInt8]? {
        if let picture = try ftp.read(previewPathOf(capture), operation, maxSize: largestPreview), !picture.isEmpty { return picture }
        // A normal picture is small enough to stand in for its preview.
        return try capture.isVideo || capture.isHdr || capture.size > largestPreview ? nil : ftp.read(capture.path, operation, maxSize: largestPreview)
    }

    /// Copies captures to this device, with one folder for each game. Files that exist already stay as they are, so a second copy only brings the new ones.
    /// Only an incomplete copy is replaced. All files are tried, the result names those that failed.
    /// - Parameters:
    ///   - folderOf: Name of the folder for a capture.
    ///   - toJpg: Turns an HDR screenshot into a JPG file. Nil keeps the files of the console.
    static func copy(
        _ ftp: ConsoleFtp, _ captures: [Capture], _ target: StorageFolder, _ operation: Operation, _ folderOf: (Capture) -> String, _ toJpg: (([UInt8]) throws -> [UInt8])?
    ) throws -> CaptureCopy {
        let total = Double(max(1, captures.reduce(0) { $0 + $1.size }))
        var folders: [String: StorageFolder] = [:]
        var files: [StorageFile] = []
        var failures: [FtpFailure] = []
        var done = 0
        var existing = 0
        for (i, capture) in captures.enumerated() {
            try operation.throwIfCancelled()
            let part = operation.part(Double(done) / total, Double(done + capture.size) / total)
            try part.report(0, 1, text: t("{0} ({1} of {2})", capture.name, i + 1, captures.count))
            done += capture.size
            let convert = capture.isHdr ? toJpg : nil
            let name = FileNames.clean(convert == nil ? capture.name : FileNames.stem(capture.name) + ".jpg")
            let folderName = FileNames.clean(folderOf(capture))
            let folder = try folders[folderName] ?? target.folder(folderName)
            folders[folderName] = folder
            let time = Int(capture.taken.timeIntervalSince1970 * 1000)
            if let present = try folder.find(name) as? StorageFile {
                // The console was still recording the video during the first copy. A file that the user has changed has another time.
                let isIncomplete = convert == nil && present.size < capture.size && abs(present.modified - time) < 3000
                if !isIncomplete {
                    files.append(present)
                    existing += 1
                    continue
                }
            }
            do {
                let file = try convert.map { try self.convert(ftp, capture, folder, name, part, $0) } ?? ftp.downloadFile(capture.path, folder, name, part)
                file.setModified(time)
                files.append(file)
            } catch let error as UserException {
                if try !ftp.isAlive(operation) { throw error }
                failures.append(FtpFailure(path: capture.path, reason: error.message))
                operation.log(Texts.titled(capture.path, error.message))
            }
        }
        try operation.report(1, 1)
        return CaptureCopy(files: files, copied: files.count - existing, existing: existing, failures: failures)
    }

    private static func convert(
        _ ftp: ConsoleFtp, _ capture: Capture, _ folder: StorageFolder, _ name: String, _ operation: Operation, _ toJpg: ([UInt8]) throws -> [UInt8]
    ) throws -> StorageFile {
        guard let picture = try ftp.read(capture.path, operation, maxSize: largestPicture) else { throw UserException(t("{0} does not exist on the console.", capture.path)) }
        try operation.report(8, 10)
        return try folder.write(name, toJpg(picture))
    }

    /// The console names a preview after its capture: "X.jpg" has "X.jpg.jpeg", all others have "X.jxr.jxr" or "X.webm.jxr".
    static func previewPathOf(_ capture: Capture) -> String {
        let isPlain = !capture.isVideo && [".jpg", ".jpeg", ".png"].contains(FileNames.ending(capture.name))
        return "\(root)/thumbnails/" + capture.path.removePrefix(root + "/") + (isPlain ? ".jpeg" : ".jxr")
    }

    /// The folder that is named like a game. IDs with NPXS belong to the system: the app that has taken the picture, or the menu that it shows.
    static func titleIdOf(_ path: String) -> String { path.components(separatedBy: "/").last { titleId.matches($0) } ?? "" }

    /// The name starts with date and time: "20260131_201500_00526534". Otherwise the time of the file counts.
    private static func timeOf(_ entry: FtpEntry) -> Date {
        let signs = Array(entry.name.utf8.prefix(15))
        func number(_ start: Int, _ count: Int) -> Int { signs[start..<start + count].reduce(0) { $0 * 10 + Int($1) - 48 } }
        if signs.count == 15 && signs[8] == 95 && signs.enumerated().allSatisfy({ $0.offset == 8 || (48...57).contains($0.element) }) {
            let time = DateComponents(year: number(0, 4), month: number(4, 2), day: number(6, 2), hour: number(9, 2), minute: number(11, 2), second: number(13, 2))
            let isReal = time.year! > 0 && (1...12).contains(time.month!) && (1...31).contains(time.day!) && time.hour! < 24 && time.minute! < 60 && time.second! < 60
            if isReal, let date = Calendar(identifier: .gregorian).date(from: time) { return date }
        }
        return Date(timeIntervalSince1970: Double(entry.modified) / 1000)
    }
}
