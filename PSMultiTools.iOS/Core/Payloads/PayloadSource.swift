import Foundation

/// A payload whose settings are written into its C source before it is built.
protocol PayloadSource {
    var title: String { get }
    /// Source file in the repository.
    var sourcePath: String { get }
    /// File name of the workflow in .github/workflows.
    var workflow: String { get }
    /// Name of the finished ZIP file.
    var downloadName: String { get }

    /// Returns the source with the chosen settings. Settings of an earlier build are replaced.
    func apply(_ source: String) throws -> String
}

private func missing(_ what: String) -> UserException {
    UserException(t("The source in the repository does not have the setting \"{0}\". It is not the version that this page knows.", what))
}

/// Puts a value between the two groups of the pattern.
private func replace(_ source: String, _ pattern: Pattern, _ value: String, _ what: String) throws -> String {
    if !pattern.isIn(source) { throw missing(what) }
    return pattern.replace(source) { $0[1] + value + $0[2] }
}

/// Puts one of several known lines in place of the one in the source.
private func choose(_ source: String, _ wanted: String, _ what: String, _ known: [String]) throws -> String {
    guard let current = known.first(where: { source.contains($0) }) else { throw missing(what) }
    return source.replacingOccurrences(of: current, with: wanted, options: .literal)
}

/// PS5 SELF decrypter: dumps decrypted programs of the running game or of the system.
struct SelfDecrypterSource: PayloadSource {
    private static let anchor = "SOCK_LOG(sock, \"[+] got auth manager: %lu\\n\", authmgr_handle);"
    private static let toInternal = "dump(sock, authmgr_handle, &offsets, \"/data/dump\");"
    private static let toUsbDrive = "dump(sock, authmgr_handle, &offsets, \"/mnt/usb0/PS5\");"
    private static let systemFolders = [
        "dump_queue_add_dir(sock, \"/\", 0);", "dump_queue_add_dir(sock, \"/system_ex/common_ex/lib\", 0);", "dump_queue_add_dir(sock, \"/system/common/lib\", 0);",
        "dump_queue_add_dir(sock, \"/system/priv/lib\", 0);", "dump_queue_add_dir(sock, \"/system/vsh\", 1);", "dump_queue_add_dir(sock, \"/system/sys\", 0);",
    ]
    private static let hostLine = Pattern("^([ \\t]*#define[ \\t]+PC_IP[ \\t]+)\"[^\"\\r\\n]*\"()", multiline: true)
    private static let portLine = Pattern("^([ \\t]*#define[ \\t]+PC_PORT[ \\t]+)[0-9]+()", multiline: true)

    let sourcePath = "PS5-SELF-Decrypter/source/main.c"
    let workflow = "ps5_self_decrypter.yml"
    let downloadName = "ps5-self-decrypter-payload.zip"
    private let host: String?
    private let port: Int?
    private let toUsb: Bool
    private let withSystem: Bool

    /// - Parameters:
    ///   - host: Device that receives the messages, nil to leave it as it is.
    ///   - toUsb: True for a USB drive, false for the internal storage.
    ///   - withSystem: Also the kernel files and the libraries of the system.
    init(host: String?, port: Int?, toUsb: Bool, withSystem: Bool) {
        self.host = host
        self.port = port
        self.toUsb = toUsb
        self.withSystem = withSystem
    }

    var title: String { t("PS5 SELF decrypter") }

    func apply(_ source: String) throws -> String {
        var text = source
        if let host { text = try replace(text, Self.hostLine, "\"\(host)\"", "PC_IP") }
        if let port { text = try replace(text, Self.portLine, String(port), "PC_PORT") }
        text = try choose(text, toUsb ? Self.toUsbDrive : Self.toInternal, t("dump folder"), [Self.toInternal, Self.toUsbDrive])

        let lineEnd = text.utf8Bytes.indexOf([13, 10]) >= 0 ? "\r\n" : "\n"
        var lines = text.components(separatedBy: lineEnd).filter { !Self.systemFolders.contains($0.trim()) }
        if withSystem {
            guard let place = lines.firstIndex(where: { $0.contains(Self.anchor) }) else {
                throw UserException(t("The source in the repository has no place for the system folders. It is not the version that this page knows."))
            }
            lines.insert(contentsOf: Self.systemFolders.map { "    " + $0 }, at: place + 1)
        }
        return lines.joined(separator: lineEnd)
    }
}

/// Where the title stands on the icon.
enum TitlePlace: CaseIterable, Hashable {
    case bottom, top, left, right

    var label: String {
        switch self {
        case .bottom: t("Bottom")
        case .top: t("Top")
        case .left: t("Left")
        case .right: t("Right")
        }
    }
}

/// App titles: draws the name of each app on its icon.
struct AppTitleSource: PayloadSource {
    private static let bottom = "int x = (w - total_w)/2, y = ascent + 10;"
    private static let top = "int x = (w - total_w)/2, y = 10;"
    private static let center = "draw_text(img,w,h,e->d_name);"
    private static let left = "draw_text_left(img,w,h,e->d_name);"
    private static let right = "draw_text_right(img,w,h,e->d_name);"
    private static let fontLine = Pattern("(float\\s+scale\\s*=\\s*stbtt_ScaleForPixelHeight\\(&fi,\\s*)[0-9]+(\\s*\\);)")

    let sourcePath = "app_title/main.c"
    let workflow = "app_title.yml"
    let downloadName = "app_title_payload.zip"
    private let fontSize: Int
    private let place: TitlePlace

    init(fontSize: Int, place: TitlePlace) {
        self.fontSize = fontSize
        self.place = place
    }

    var title: String { t("App titles") }

    func apply(_ source: String) throws -> String {
        var text = try replace(source, Self.fontLine, String(fontSize), t("font size"))
        text = try choose(text, place == .top ? Self.top : Self.bottom, t("text position"), [Self.bottom, Self.top])
        let call = place == .left ? Self.left : place == .right ? Self.right : Self.center
        return try choose(text, call, t("text alignment"), [Self.center, Self.left, Self.right])
    }
}
