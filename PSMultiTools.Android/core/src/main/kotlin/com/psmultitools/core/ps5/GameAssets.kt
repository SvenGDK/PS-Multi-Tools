package com.psmultitools.core.ps5

import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.imaging.PictureSize
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.imaging.smaller
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.walk
import com.psmultitools.core.text.t

/** Kind of a game file, which decides how it is shown. */
enum class AssetKind {
    Video,
    Sound,
    Picture,
    Font,
    ;

    /** Name of the group, for a filter. */
    val label: String
        get() = when (this) {
            Video -> t("Videos")
            Sound -> t("Sounds")
            Picture -> t("Pictures")
            Font -> t("Fonts")
        }
}

/** A file of a game that can be shown. [path] starts at the opened folder. */
class GameAsset(val file: StorageFile, val path: String, val kind: AssetKind, val size: Long) {
    val name: String get() = path.substringAfterLast('/')

    /** Folder below the opened one, "" for files directly in it. */
    val folder: String get() = path.substringBeforeLast('/', "")
}

/** A filter with the number of its files. The kind is null for all files. */
class AssetFilter(name: String, val kind: AssetKind?, val count: Int) {
    val label: String = "$name ($count)"
}

/** A picture of a game. [texture] is only there for DDS files, all others are decoded by Android. */
class AssetPicture(val size: PictureSize, val texture: Picture?) {
    val sizeText: String get() = t("{0} x {1} pixels", size.width, size.height)
}

/** Finds videos, sounds, pictures and fonts in a game folder. */
object GameAssets {
    private const val MAX_PICTURE = 256L shl 20

    /** Enough for the largest texture that can be decoded. Smaller sizes of the same texture follow behind it. */
    private const val MAX_TEXTURE = (128 shl 20) + 256
    private const val MAX_HEADER = 1 shl 20

    private val kinds = mapOf(
        ".mp4" to AssetKind.Video,
        ".webm" to AssetKind.Video,
        ".ogg" to AssetKind.Sound,
        ".at9" to AssetKind.Sound,
        ".wav" to AssetKind.Sound,
        ".png" to AssetKind.Picture,
        ".jpg" to AssetKind.Picture,
        ".jpeg" to AssetKind.Picture,
        ".dds" to AssetKind.Picture,
        ".ttf" to AssetKind.Font,
        ".otf" to AssetKind.Font,
    )

    fun kindOf(name: String): AssetKind? = kinds[FileNames.extension(name)]

    /** All assets below a folder, videos first, then sounds, pictures and fonts. */
    fun find(folder: StorageFolder, operation: Operation): List<GameAsset> {
        operation.begin(t("Searching {0}", folder.name))
        val found = ArrayList<GameAsset>()
        for ((path, entry) in folder.walk(operation)) {
            val kind = kindOf(entry.name) ?: continue
            if (entry !is StorageFile) continue
            found += GameAsset(entry, path, kind, entry.size)
            if (found.size % 500 == 0) operation.begin(t(found.size, "{0} file found", "{0} files found", found.size))
        }
        return found.sortedWith(compareBy<GameAsset> { it.kind }.thenBy { it.path.uppercase() })
    }

    /** Text for a folder without assets. */
    fun emptyText(folder: StorageFolder): String = t("{0} contains no videos, sounds, pictures or fonts that can be shown.", folder.name)

    /** All files and every kind that has files. */
    fun filters(assets: List<GameAsset>): List<AssetFilter> = listOf(AssetFilter(t("All"), null, assets.size)) +
        AssetKind.entries.map { kind -> AssetFilter(kind.label, kind, assets.count { it.kind == kind }) }.filter { it.count > 0 }

    /** Assets of one kind, or of all kinds, whose path contains a text. */
    fun filter(assets: List<GameAsset>, kind: AssetKind?, search: String): List<GameAsset> =
        search.trim().let { text -> assets.filter { (kind == null || it.kind == kind) && it.path.contains(text, ignoreCase = true) } }

    /**
     * Size of a picture, and the pixels of a texture.
     * @param maxSide Longest side for the page. To save a texture as PNG, take Int.MAX_VALUE.
     */
    fun readPicture(asset: GameAsset, maxSide: Int = 1920): AssetPicture {
        if (asset.size > MAX_PICTURE) throw UserException(t("The picture is too large to be shown."))
        return asset.file.open().use { source ->
            val header = source.readUpTo(0, MAX_HEADER)
            if (!DdsImage.isDds(header)) return@use AssetPicture(Pictures.sizeOf(header), null)
            val picture = DdsImage.decode(if (source.size <= header.size) header else source.readUpTo(0, MAX_TEXTURE))
            AssetPicture(PictureSize(picture.width, picture.height), picture.smaller(maxSide))
        }
    }
}
