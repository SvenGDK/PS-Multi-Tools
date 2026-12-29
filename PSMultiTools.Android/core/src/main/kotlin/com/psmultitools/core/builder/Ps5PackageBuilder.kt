package com.psmultitools.core.builder

import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * Result of a build.
 * @property notes Things the user should know, for example pictures with a wrong size.
 */
class Ps5BuildResult internal constructor(val file: StorageFile, val notes: List<String>)

/**
 * What the user can choose for a package.
 * @property passcode The 32 characters that encrypt the network files and the license.
 * @property isPacked Packs the files. Takes longer and gives a smaller package.
 * @property isAddOn Additional content without a program of its own.
 * @property entitlementKey The 16 bytes of an add-on that the game can ask for, as 32 hexadecimal digits.
 */
class Ps5PackageOptions(
    val passcode: String = DEFAULT_PASSCODE,
    val isPacked: Boolean = true,
    val isAddOn: Boolean = false,
    val entitlementKey: String = DEFAULT_ENTITLEMENT_KEY,
) {
    companion object {
        const val DEFAULT_PASSCODE = "00000000000000000000000000000000"
        const val DEFAULT_ENTITLEMENT_KEY = "00000000000000000000000000000000"

        /** The reason why a package cannot have this passcode, null for a right one. */
        fun checkPasscode(passcode: String): String? = when {
            passcode.length != 32 -> t("The passcode needs 32 characters. It has {0}.", passcode.length)
            passcode.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_' } -> null
            else -> t("The passcode can only contain digits, letters without accents, - and _.")
        }

        /** The reason why an add-on cannot have this key, null for a right one. */
        fun checkEntitlementKey(key: String): String? =
            if (readKey(key) == null) t("The key of an add-on needs 32 hexadecimal digits (0 to 9 and a to f).") else null

        /** Blanks around the digits and 0x in front of them are fine. */
        internal fun readKey(key: String): ByteArray? {
            val text = key.trim()
            val digits = if (text.startsWith("0x", ignoreCase = true)) text.substring(2) else text
            return if (digits.length == 32) parseHex(digits) else null
        }
    }
}

/**
 * Builds packages without the publishing tools. They are always fake-signed: all programs get their signature on the way into the package, and the image has the
 * form that kstuff needs. The build only reads the files of the app.
 */
object Ps5PackageBuilder {
    private const val SYSTEM_FILES = "sce_sys/"
    private const val ICON_SIZE = 512
    private const val BACKGROUND_WIDTH = 3840
    private const val BACKGROUND_HEIGHT = 2160

    /** Builds a package as [name] in [folder]. An existing file stays until the new package is complete. */
    fun build(files: Ps5AppFiles, folder: StorageFolder, name: String, options: Ps5PackageOptions, operation: Operation): Ps5BuildResult =
        build(files, folder, name, options, operation, PackageRsa::encrypt)

    internal fun build(files: Ps5AppFiles, folder: StorageFolder, name: String, options: Ps5PackageOptions, operation: Operation, encrypt: Encrypt): Ps5BuildResult {
        operation.begin(t("Reading the files"))
        (Ps5PackageOptions.checkPasscode(options.passcode) ?: if (options.isAddOn) Ps5PackageOptions.checkEntitlementKey(options.entitlementKey) else null)
            ?.let { throw UserException(it) }
        // Saved games belong to the keystone, and add-ons have none.
        val tree = if (options.isAddOn) files.tree.change { file -> file.takeUnless { it.path.equals("${SYSTEM_FILES}keystone", ignoreCase = true) } } else files.tree
        checkParam(files)
        val notes = checkPictures(tree)
        if (!options.isPacked) folder.requireSpace(files.size)

        val key = if (options.isAddOn) Ps5PackageOptions.readKey(options.entitlementKey) else null
        val builder = PackageBuilder(options.passcode, options.isAddOn, options.isPacked, key, operation, encrypt)
        val file = builder.build(tree, folder, name)
        return Ps5BuildResult(file, notes + builder.warnings)
    }

    /** Checks the values that a package repeats, so that the user knows which one to change. */
    private fun checkParam(files: Ps5AppFiles) {
        val param = files.readParam()
        fun wrong(problem: String, value: String, example: String) =
            UserException(Texts.sentences(problem, if (value.isEmpty()) t("It is empty.") else t("It is {0}.", value), t("It has to look like {0}.", example)))
        if (Ps5Shortcut.checkContentId(param.contentId) != null) throw wrong(t("The content ID in param.json cannot be used."), param.contentId, Ps5Shortcut.DEFAULT_CONTENT_ID)
        if (Ps5Shortcut.checkVersion(param.contentVersion) != null) throw wrong(t("The content version in param.json cannot be used."), param.contentVersion, "01.000.000")
    }

    /** The console shows pictures with another size at the wrong place or not at all. */
    private fun checkPictures(files: SourceTree): List<String> {
        val notes = ArrayList<String>()
        for (file in files.files.filter { it.path.startsWith(SYSTEM_FILES, ignoreCase = true) && it.path.endsWith(".png", ignoreCase = true) }) {
            val name = file.path.substring(SYSTEM_FILES.length).lowercase()
            val isIcon = name.startsWith("icon0")
            if (!isIcon && !(name.startsWith("pic") && name.length > 3 && name[3] in '0'..'2')) continue
            val size = try {
                Pictures.sizeOf(file.read())
            } catch (error: UserException) {
                throw UserException(t("{0} is not a picture that can be read. {1}", file.path, error.message), error)
            }
            val width = if (isIcon) ICON_SIZE else BACKGROUND_WIDTH
            val height = if (isIcon) ICON_SIZE else BACKGROUND_HEIGHT
            if (size.width != width || size.height != height) notes += t("{0} has {1} x {2} pixels. The console expects {3} x {4}.", name, size.width, size.height, width, height)
        }
        return notes
    }
}
