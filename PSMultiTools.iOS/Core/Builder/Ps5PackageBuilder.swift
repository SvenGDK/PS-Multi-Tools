import Foundation

/// Result of a build.
struct Ps5BuildResult {
    let file: StorageFile
    /// Things the user should know, for example pictures with a wrong size.
    let notes: [String]
}

/// What the user can choose for a package.
struct Ps5PackageOptions {
    static let defaultPasscode = "00000000000000000000000000000000"
    static let defaultEntitlementKey = "00000000000000000000000000000000"

    /// The 32 characters that encrypt the network files and the license.
    var passcode = defaultPasscode
    /// Packs the files. Takes longer and gives a smaller package.
    var isPacked = true
    /// Additional content without a program of its own.
    var isAddOn = false
    /// The 16 bytes of an add-on that the game can ask for, as 32 hexadecimal digits.
    var entitlementKey = defaultEntitlementKey

    /// The reason why a package cannot have this passcode, nil for a right one.
    static func checkPasscode(_ passcode: String) -> String? {
        let length = passcode.utf16.count
        if length != 32 { return t("The passcode needs 32 characters. It has {0}.", length) }
        return hasOnlyAllowedSigns(passcode) ? nil : t("The passcode can only contain digits, letters without accents, - and _.")
    }

    static func hasOnlyAllowedSigns(_ passcode: String) -> Bool {
        passcode.unicodeScalars.allSatisfy {
            switch $0 {
            case "a"..."z", "A"..."Z", "0"..."9", "-", "_": true
            default: false
            }
        }
    }

    /// The reason why an add-on cannot have this key, nil for a right one.
    static func checkEntitlementKey(_ key: String) -> String? {
        readKey(key) == nil ? t("The key of an add-on needs 32 hexadecimal digits (0 to 9 and a to f).") : nil
    }

    /// Blanks around the digits and 0x in front of them are fine.
    static func readKey(_ key: String) -> [UInt8]? {
        let text = key.trim()
        let digits = text.hasPrefixIgnoreCase("0x") ? String(text.dropFirst(2)) : text
        return digits.utf8.count == 32 ? parseHex(digits) : nil
    }
}

/// Builds packages without the publishing tools. They are always fake-signed: all programs get their signature on the way into the package, and the image has the
/// form that kstuff needs. The build only reads the files of the app.
enum Ps5PackageBuilder {
    private static let systemFiles = "sce_sys/"
    private static let iconSize = 512
    private static let backgroundWidth = 3840
    private static let backgroundHeight = 2160

    /// Builds a package as `name` in `folder`. An existing file stays until the new package is complete.
    /// - Parameter encrypt: Encrypts the keys of the package.
    static func build(
        _ files: Ps5AppFiles, _ folder: StorageFolder, _ name: String, _ options: Ps5PackageOptions, _ operation: Operation, encrypt: @escaping Encrypt = PackageRsa.encrypt
    ) throws -> Ps5BuildResult {
        try operation.begin(t("Reading the files"))
        let problem = Ps5PackageOptions.checkPasscode(options.passcode) ?? (options.isAddOn ? Ps5PackageOptions.checkEntitlementKey(options.entitlementKey) : nil)
        if let problem { throw UserException(problem) }
        // Saved games belong to the keystone, and add-ons have none.
        let tree = options.isAddOn ? files.tree.change { $0.path.equalsIgnoreCase(systemFiles + "keystone") ? nil : $0 } : files.tree
        try checkParam(files)
        let notes = try checkPictures(tree)
        if !options.isPacked { try folder.requireSpace(files.size) }

        let key = options.isAddOn ? Ps5PackageOptions.readKey(options.entitlementKey) : nil
        let builder = PackageBuilder(
            passcode: options.passcode, isAddOn: options.isAddOn, isPacked: options.isPacked, entitlementKey: key, operation: operation, encrypt: encrypt
        )
        // Nothing of a build stays in memory for the next one.
        let file = try autoreleasepool { try builder.build(tree, folder, name) }
        return Ps5BuildResult(file: file, notes: notes + builder.warnings)
    }

    /// Checks the values that a package repeats, so that the user knows which one to change.
    private static func checkParam(_ files: Ps5AppFiles) throws {
        let param = try files.readParam()
        func wrong(_ problem: String, _ value: String, _ example: String) -> UserException {
            UserException(Texts.sentences(problem, value.isEmpty ? t("It is empty.") : t("It is {0}.", value), t("It has to look like {0}.", example)))
        }
        if Ps5Shortcut.checkContentId(param.contentId) != nil { throw wrong(t("The content ID in param.json cannot be used."), param.contentId, Ps5Shortcut.defaultContentId) }
        if Ps5Shortcut.checkVersion(param.contentVersion) != nil { throw wrong(t("The content version in param.json cannot be used."), param.contentVersion, "01.000.000") }
    }

    /// The console shows pictures with another size at the wrong place or not at all.
    private static func checkPictures(_ files: SourceTree) throws -> [String] {
        var notes: [String] = []
        for file in files.files where file.path.hasPrefixIgnoreCase(systemFiles) && file.path.hasSuffixIgnoreCase(".png") {
            let name = String(file.path.dropFirst(systemFiles.count)).lowercased()
            let isIcon = name.hasPrefix("icon0")
            if !isIcon && !["pic0", "pic1", "pic2"].contains(where: { name.hasPrefix($0) }) { continue }
            let size: PictureSize
            do {
                size = try Pictures.sizeOf(try file.read())
            } catch let error as UserException {
                throw UserException(t("{0} is not a picture that can be read. {1}", file.path, error.message), cause: error)
            }
            let width = isIcon ? iconSize : backgroundWidth
            let height = isIcon ? iconSize : backgroundHeight
            if size.width != width || size.height != height {
                notes.append(t("{0} has {1} x {2} pixels. The console expects {3} x {4}.", name, size.width, size.height, width, height))
            }
        }
        return notes
    }
}
