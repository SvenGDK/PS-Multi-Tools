package com.psmultitools.core.cards

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import java.io.OutputStream
import java.time.LocalDateTime

/**
 * The content of a new, formatted card.
 * @param megabytes 8, 16, 32 or 64. Games are only made for 8 MB.
 * @param hasEcc True for PCSX2 and the PS3, false for Open PS2 Loader.
 * @param time Time of the root folder.
 */
internal class NewCard(megabytes: Int, private val hasEcc: Boolean, private val time: LocalDateTime) {
    private val clusters = megabytes * 1024
    private val fatClusters = (clusters * 4 - 1) / CardImage.CLUSTER_SIZE + 1
    private val firstIndirect = CardImage.CLUSTERS_PER_BLOCK
    private val indirectClusters = (fatClusters * 4 - 1) / CardImage.CLUSTER_SIZE + 1
    private val firstFat = firstIndirect + indirectClusters
    private val firstData = firstFat + fatClusters
    private val blocks = clusters / CardImage.CLUSTERS_PER_BLOCK
    private val spareBlock = blocks - 2
    private val dataEnd = spareBlock * CardImage.CLUSTERS_PER_BLOCK - firstData

    val stride = CardPages.strideOf(hasEcc)
    val pageCount = clusters * CardImage.PAGES_PER_CLUSTER

    /** Size of the file. */
    val size = pageCount.toLong() * stride

    /** The pages of the superblock, the allocation table and the root folder. All others have the value of erased memory. */
    val usedPages: List<Int> = listOf(0) + (firstIndirect * CardImage.PAGES_PER_CLUSTER until (firstData + 1) * CardImage.PAGES_PER_CLUSTER)

    /** The content of a used page. */
    fun page(number: Int): ByteArray {
        val data = ByteArray(stride) { CardImage.ERASED }
        val cluster = number / CardImage.PAGES_PER_CLUSTER
        when {
            number == 0 -> writeSuperblock(data)
            cluster < firstFat -> writeNumbers(data, number - firstIndirect * CardImage.PAGES_PER_CLUSTER) { if (it < fatClusters) firstFat + it else -1 }
            cluster < firstData -> writeNumbers(data, number - firstFat * CardImage.PAGES_PER_CLUSTER) { i ->
                if (i in 1 until dataEnd) CardImage.FREE_CLUSTER.toInt() else CardImage.LAST_CLUSTER.toInt()
            }
            number % CardImage.PAGES_PER_CLUSTER == 0 -> CardImage.writeEntry(data, ".", CardImage.NEW_FOLDER, 2, 0, 0, time)
            else -> CardImage.writeEntry(data, "..", CardImage.ROOT_PARENT, 0, 0, 0, time)
        }
        if (hasEcc) CardEcc.updateUnlessErased(data, 0)
        return data
    }

    /** Writes the numbers of one page of a table. */
    private inline fun writeNumbers(data: ByteArray, page: Int, value: (Int) -> Int) {
        for (i in 0 until CardImage.NUMBERS_PER_PAGE) data.putI32le(i * 4, value(page * CardImage.NUMBERS_PER_PAGE + i))
    }

    /** The values from 340 on are working data that the console writes too. */
    private fun writeSuperblock(data: ByteArray) {
        data.fill(0, 0, 384)
        CardImage.MAGIC.toByteArray().copyInto(data)
        "1.2.0.0".toByteArray().copyInto(data, 28)
        data.putU16le(40, CardImage.PAGE_SIZE)
        data.putU16le(42, CardImage.PAGES_PER_CLUSTER)
        data.putU16le(44, CardImage.PAGES_PER_BLOCK)
        data.putU16le(46, 0xFF00)
        val numbers = intArrayOf(clusters, firstData, dataEnd, 0, blocks - 1, spareBlock)
        for (i in numbers.indices) data.putI32le(48 + i * 4, numbers[i])
        for (i in 0 until indirectClusters) data.putI32le(80 + i * 4, firstIndirect + i)
        data.fill(CardImage.ERASED, 208, 336)
        data[336] = 2
        data[337] = 0x2B
        val working = intArrayOf(CardImage.CLUSTER_SIZE, CardImage.CLUSTER_SIZE / 4, CardImage.CLUSTERS_PER_BLOCK, -1, 0, 0, 0, clusters / 1000 * 1000 + 1, 0, 0, -1)
        for (i in working.indices) data.putI32le(340 + i * 4, working[i])
    }

    /** Writes the complete image. */
    fun writeTo(output: OutputStream, operation: Operation) {
        val used = usedPages.toHashSet()
        val erased = ByteArray(stride) { CardImage.ERASED }
        for (number in 0 until pageCount) {
            if (number % 1024 == 0) operation.report(number.toLong() * stride, pageCount.toLong() * stride)
            output.write(if (number in used) page(number) else erased)
        }
    }
}
