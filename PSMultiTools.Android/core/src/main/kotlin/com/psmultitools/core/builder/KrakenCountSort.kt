// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/**
 * Sorts up to 32 byte values by their counts. Values with the same count end up in the order that this way of sorting gives them. The packing tool
 * has the same order, and it decides which value gets the shorter code. That is why no other way of sorting can be used here.
 */
internal class KrakenCountSort(private val counts: IntArray, private val values: IntArray) {
    /** Sorts the first [count] counts, the lowest first, and the values with them. */
    fun sort(count: Int) {
        var room = 0
        var size = count
        while (size > 0) {
            room++
            size = (size shr 1) + (size shr 2)
        }

        // Parts that wait. A part is sorted with a heap when there is no room left.
        val firsts = IntArray(room)
        val lasts = IntArray(room)
        var parts = 0
        var first = 0
        var last = count - 1
        while (true) {
            size = last - first + 1
            val middle = first + (size shr 1)
            if (size > 4 && parts < room) {
                sortThree(first, middle, last)
                val left = divide(first, middle, last)
                val right = rightPart

                // The smaller part waits.
                if (last - right < left - first) {
                    firsts[parts] = right
                    lasts[parts++] = last
                    last = left
                } else {
                    firsts[parts] = first
                    lasts[parts++] = left
                    first = right
                }
                continue
            }

            if (size > 4) {
                sortThree(first, middle, last)
                sortWithHeap(first, size)
            } else if (size > 2) {
                sortThree(first, middle, last)
                if (size == 4) insertSecond(first, last)
            } else if (size == 2 && counts[last] < counts[first]) {
                swap(first, last)
            }

            if (parts == 0) return
            first = firsts[--parts]
            last = lasts[parts]
        }
    }

    private fun swap(a: Int, b: Int) {
        val count = counts[a]
        counts[a] = counts[b]
        counts[b] = count
        val value = values[a]
        values[a] = values[b]
        values[b] = value
    }

    private fun sortThree(a: Int, b: Int, c: Int) {
        if (counts[b] < counts[a]) {
            if (counts[b] >= counts[c]) {
                swap(a, c)
                return
            }
            swap(a, b)
            if (counts[b] >= counts[c]) swap(b, c)
        } else if (counts[c] < counts[b]) {
            swap(b, c)
            if (counts[b] <= counts[a]) swap(a, b)
        }
    }

    /** Sorts the second one of four entries when the others are sorted. */
    private fun insertSecond(first: Int, last: Int) {
        val second = first + 1
        val third = first + 2
        if (counts[third] < counts[second]) {
            swap(second, third)
            if (counts[third] >= counts[last]) swap(third, last)
        } else if (counts[second] < counts[first]) {
            swap(first, second)
        }
    }

    /** The start of the right part after [divide]. */
    private var rightPart = 0

    /**
     * Moves the entries below the middle one to the left and the ones above it to the right. Entries with the same count next to it are ready.
     * Returns the end of the left part.
     */
    private fun divide(first: Int, middle: Int, last: Int): Int {
        swap(first, middle)
        var left = first
        var right = last
        while (true) {
            do right-- while (counts[first] < counts[right])
            if (right <= left) break
            do left++ while (counts[left] < counts[first])
            if (right <= left) {
                left--
                break
            }
            swap(left, right)
        }
        swap(first, left)

        val count = counts[left]
        right = left
        do right++ while (right < last && counts[right] <= count)
        do left-- while (left > first && counts[left] >= count)
        rightPart = right
        return left
    }

    private fun sortWithHeap(start: Int, size: Int) {
        for (i in size / 2 - 1 downTo 0) siftDown(start, i, size)
        for (end in size - 1 downTo 1) {
            swap(start, start + end)
            siftDown(start, 0, end)
        }
    }

    private fun siftDown(start: Int, from: Int, size: Int) {
        var i = from
        var child = 2 * i + 1
        while (child < size) {
            if (child + 1 < size && counts[start + child] < counts[start + child + 1]) child++
            if (counts[start + i] >= counts[start + child]) return
            swap(start + i, start + child)
            i = child
            child = 2 * i + 1
        }
    }
}
