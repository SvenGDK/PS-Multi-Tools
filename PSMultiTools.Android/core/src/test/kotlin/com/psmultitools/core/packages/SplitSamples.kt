package com.psmultitools.core.packages

/** The files of a disc backup and of split packages. */
internal object SplitSamples {
    /** End of the container. The data behind it is not on a disc. */
    private const val DISC_SIZE = 0xF0000
    private const val FIRST = 0x50000
    private const val SECOND = 0xD0000

    fun disc(): LinkedHashMap<String, ByteArray> {
        val pack = TestData.read("ps5.pkg")
        return linkedMapOf(
            "app.json" to TestData.read("app.json"), "app.crc" to TestData.read("app.crc"),
            "app_0.pkg" to pack.copyOfRange(0, FIRST), "app_1.pkg" to pack.copyOfRange(FIRST, SECOND), "app_sc.pkg" to pack.copyOfRange(SECOND, DISC_SIZE),
        )
    }

    /** One package of the PS5 (x) and one of the PS4 (y). */
    fun packages(): LinkedHashMap<String, ByteArray> {
        val ps5 = TestData.read("ps5.pkg")
        val ps4 = TestData.read("ps4.pkg")
        return linkedMapOf(
            "x_0.pkg" to ps5.copyOfRange(0, FIRST), "x_1.pkg" to ps5.copyOfRange(FIRST, SECOND), "x_sc.pkg" to ps5.copyOfRange(SECOND, DISC_SIZE),
            "y_0.pkg" to ps4.copyOfRange(0, 0x1000), "y_1.pkg" to ps4.copyOfRange(0x1000, 0x2000),
        )
    }

    /** Runs commands with a semicolon in between: "delete FILE", "copy FROM TO", "change FILE CHANGES" as in [TestData.change] and "text FILE OLD NEW". */
    fun change(files: LinkedHashMap<String, ByteArray>, commands: String) {
        for (words in commands.split(';').filter { it.isNotEmpty() }.map { it.split(' ') }) {
            val file = words[1]
            when (words[0]) {
                "delete" -> files.remove(file)
                "copy" -> files[words[2]] = files.getValue(file)
                "change" -> files[file] = TestData.change(files.getValue(file), words[2])
                else -> files[file] = (if (words[2].isEmpty()) words[3] else String(files.getValue(file)).also { check(words[2] in it) }.replace(words[2], words[3])).toByteArray()
            }
        }
    }
}
