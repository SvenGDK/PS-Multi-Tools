package com.psmultitools.core.builder

import com.psmultitools.core.Expected
import com.psmultitools.core.io.sha256
import com.psmultitools.core.media.MemoryFolder

/** Lists of samples and what the C# library made of them. */
internal object BuildData {
    fun lines(name: String): List<String> = Expected.text("builder/$name").split('\n').filter { it.isNotEmpty() && !it.startsWith('#') }

    /** The lines below each "[name]". */
    fun groups(name: String): Map<String, List<String>> {
        val groups = LinkedHashMap<String, ArrayList<String>>()
        var group = ArrayList<String>()
        for (line in lines(name)) if (line.startsWith('[')) group = groups.getOrPut(line.trim('[', ']')) { ArrayList() } else group += line
        return groups
    }

    /** Real packages have random bytes in their encrypted keys. The C# program that made the expected values uses this function, too. */
    fun encrypt(modulus: ByteArray, data: ByteArray): ByteArray {
        var result = ByteArray(0)
        var i = 0
        while (result.size < modulus.size) result += sha256(byteArrayOf((i++).toByte()) + modulus + data)
        return result.copyOf(modulus.size)
    }

    /** The files of a sample in a folder. */
    fun folderOf(case: Samples.Case): MemoryFolder {
        val root = MemoryFolder("SOURCE")
        for (file in case.files) {
            val parts = file.path.split('/')
            val folder = parts.dropLast(1).fold(root) { folder, name -> folder.folder(name) as MemoryFolder }
            if (file.kind == "folder") folder.folder(parts.last()) else folder.put(parts.last(), file.data)
        }
        return root
    }

    fun case(name: String): Samples.Case = Samples.read(lines("packages.txt")).first { it.name == name }

    /** Every difference between two lists, for the message of a test. */
    fun compare(name: String, expected: List<String>?, actual: List<String>): List<String> {
        if (expected == actual) return emptyList()
        val wanted = expected.orEmpty()
        val differences = wanted.filter { it !in actual }.map { "- $it" } + actual.filter { it !in wanted }.map { "+ $it" }
        return listOf("[$name]") + differences.ifEmpty { listOf("The lines have another order.") }
    }
}
