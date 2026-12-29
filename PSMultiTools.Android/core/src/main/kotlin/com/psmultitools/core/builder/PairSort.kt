// Ported from the .NET runtime, https://github.com/dotnet/runtime, file ArraySortHelper.cs
// Copyright (c) .NET Foundation and Contributors
// License: MIT
package com.psmultitools.core.builder

/**
 * Sorts numbers together with the values that belong to them. Which one of two equal numbers comes first depends on the steps of the sorting. They are the same as in
 * the .NET runtime, so that the pictures in a package are the same as the ones of the desktop program.
 */
internal object PairSort {
    /** Shorter parts are sorted by insertion. */
    private const val SHORT_PART = 16

    /** Sorts the complete arrays, the lowest number first. There must be no NaN. */
    fun sort(keys: FloatArray, values: ByteArray) = sort(keys, values, 0, keys.size, 2 * (32 - Integer.numberOfLeadingZeros(keys.size)))

    /** @param depth When the parts get so deep, they are too uneven for this method. */
    private fun sort(keys: FloatArray, values: ByteArray, start: Int, count: Int, depth: Int) {
        var size = count
        var left = depth
        while (size > 1) {
            if (size == 2) {
                order(keys, values, start, start + 1)
                return
            }
            if (size == 3) {
                order(keys, values, start, start + 1)
                order(keys, values, start, start + 2)
                order(keys, values, start + 1, start + 2)
                return
            }
            if (size <= SHORT_PART) {
                sortByInsertion(keys, values, start, size)
                return
            }
            if (left == 0) {
                sortByHeap(keys, values, start, size)
                return
            }
            left--
            val pivot = divide(keys, values, start, size)
            sort(keys, values, pivot + 1, start + size - pivot - 1, left)
            size = pivot - start
        }
    }

    /** Puts everything that is smaller than one of the numbers in front of it. Returns its place. */
    private fun divide(keys: FloatArray, values: ByteArray, start: Int, size: Int): Int {
        val last = start + size - 1
        val middle = start + (size - 1 shr 1)
        order(keys, values, start, middle)
        order(keys, values, start, last)
        order(keys, values, middle, last)
        val pivot = keys[middle]
        swap(keys, values, middle, last - 1)
        var left = start
        var right = last - 1
        while (left < right) {
            while (left < last - 1 && pivot > keys[++left]) continue
            while (right > start && pivot < keys[--right]) continue
            if (left >= right) break
            swap(keys, values, left, right)
        }
        if (left != last - 1) swap(keys, values, left, last - 1)
        return left
    }

    private fun sortByInsertion(keys: FloatArray, values: ByteArray, start: Int, size: Int) {
        for (i in start until start + size - 1) {
            val key = keys[i + 1]
            val value = values[i + 1]
            var j = i
            while (j >= start && key < keys[j]) {
                keys[j + 1] = keys[j]
                values[j + 1] = values[j]
                j--
            }
            keys[j + 1] = key
            values[j + 1] = value
        }
    }

    private fun sortByHeap(keys: FloatArray, values: ByteArray, start: Int, size: Int) {
        for (i in (size shr 1) downTo 1) sink(keys, values, start, i, size)
        for (i in size downTo 2) {
            swap(keys, values, start, start + i - 1)
            sink(keys, values, start, 1, i - 1)
        }
    }

    private fun sink(keys: FloatArray, values: ByteArray, start: Int, from: Int, size: Int) {
        val key = keys[start + from - 1]
        val value = values[start + from - 1]
        var i = from
        while (i <= size shr 1) {
            var child = 2 * i
            if (child < size && keys[start + child - 1] < keys[start + child]) child++
            if (key >= keys[start + child - 1]) break
            keys[start + i - 1] = keys[start + child - 1]
            values[start + i - 1] = values[start + child - 1]
            i = child
        }
        keys[start + i - 1] = key
        values[start + i - 1] = value
    }

    /** Exchanges two numbers when the first one is larger. */
    private fun order(keys: FloatArray, values: ByteArray, first: Int, second: Int) {
        if (keys[first] > keys[second]) swap(keys, values, first, second)
    }

    private fun swap(keys: FloatArray, values: ByteArray, first: Int, second: Int) {
        val key = keys[first]
        keys[first] = keys[second]
        keys[second] = key
        val value = values[first]
        values[first] = values[second]
        values[second] = value
    }
}
