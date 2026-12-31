import Foundation

/// Brings back the icons of installed apps after the payload "App titles" has written on them. The console keeps every icon
/// twice: icon0.png is the one the payload changes, icon0.dds still has the original picture.
enum OriginalIcons {
    private static let folder = "/user/appmeta"

    /// The original icons (icon0.dds) of all installed apps.
    static func find(_ console: ConsoleFtp, _ operation: Operation) throws -> [FtpEntry] {
        try console.listTree(folder, operation).filter { !$0.isFolder && $0.name.equalsIgnoreCase("icon0.dds") }
    }

    /// Writes a new icon0.png next to each original.
    static func restore(_ console: ConsoleFtp, _ icons: [FtpEntry], _ operation: Operation) throws -> Outcome {
        var restored = 0
        var failed = 0
        for (index, icon) in icons.enumerated() {
            let folder = RemotePath.folderOf(icon.path)
            let app = RemotePath.nameOf(folder)
            try operation.report(index, icons.count, text: t("Restoring {0}", app))
            do {
                if try restore(console, icon.path, RemotePath.combine(folder, "icon0.png"), operation) {
                    operation.log(t("{0}: restored", app))
                    restored += 1
                } else {
                    operation.log(t("{0}: already restored", app))
                }
            } catch let error as UserException {
                operation.log(Texts.titled(app, describe(error)))
                failed += 1
            }
        }
        try operation.report(1, 1)
        let text = restored == 0 && failed == 0
            ? t("All icons are already the originals.")
            : t(restored, "{0} icon was restored. Restart the PS5 to see it.", "{0} icons were restored. Restart the PS5 to see them.", restored)
        if failed == 0 { return Outcome(message: text) }
        let problem = t(failed, "{0} icon could not be restored. See the log.", "{0} icons could not be restored. See the log.", failed)
        return Outcome(message: Texts.sentences(text, problem), state: .warning)
    }

    /// False when the picture is the original already.
    private static func restore(_ console: ConsoleFtp, _ original: String, _ target: String, _ operation: Operation) throws -> Bool {
        guard let data = try console.read(original, operation) else { throw UserException(t("The icon disappeared.")) }
        let picture = try DdsImage.decode(data).toPng()
        if try console.read(target, operation) == picture { return false }
        try console.write(target, picture, operation)
        return true
    }
}
