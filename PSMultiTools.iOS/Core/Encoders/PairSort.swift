// Based on the .NET runtime, https://github.com/dotnet/runtime, file ArraySortHelper.cs
// Copyright (c) .NET Foundation and Contributors
// License: MIT
import Foundation

/// Sorts numbers together with the values that belong to them. Which one of two equal numbers comes first depends on the steps of the sorting. They are the same as in
/// the .NET runtime, so that the pictures in a package are the same as the ones of the desktop program.
struct PairSort {
    /// Shorter parts are sorted by insertion.
    private static let shortPart = 16

    private let keys: UnsafeMutablePointer<Float>
    private let values: UnsafeMutablePointer<UInt8>

    /// Sorts `count` numbers, the lowest one first. There must be no NaN.
    static func sort(_ keys: UnsafeMutablePointer<Float>, _ values: UnsafeMutablePointer<UInt8>, _ count: Int) {
        PairSort(keys: keys, values: values).sort(count, 2 * (Int.bitWidth - count.leadingZeroBitCount))
    }

    /// Sorts the first pairs.
    /// - Parameter depth: When the parts get so deep, they are too uneven for this method.
    private func sort(_ count: Int, _ depth: Int) {
        var size = count
        var left = depth
        while size > 1 {
            if size == 2 {
                order(0, 1)
                return
            }
            if size == 3 {
                order(0, 1)
                order(0, 2)
                order(1, 2)
                return
            }
            if size <= Self.shortPart {
                sortByInsertion(size)
                return
            }
            if left == 0 {
                sortByHeap(size)
                return
            }
            left -= 1
            let pivot = divide(size)
            PairSort(keys: keys + pivot + 1, values: values + pivot + 1).sort(size - pivot - 1, left)
            size = pivot
        }
    }

    /// Puts everything that is smaller than one of the numbers in front of it. Returns its place.
    private func divide(_ size: Int) -> Int {
        let last = size - 1
        let middle = last >> 1
        order(0, middle)
        order(0, last)
        order(middle, last)
        let pivot = keys[middle]
        swap(middle, last - 1)
        var left = 0
        var right = last - 1
        while left < right {
            repeat { left += 1 } while left < last - 1 && pivot > keys[left]
            repeat { right -= 1 } while right > 0 && pivot < keys[right]
            if left >= right { break }
            swap(left, right)
        }
        if left != last - 1 { swap(left, last - 1) }
        return left
    }

    private func sortByInsertion(_ size: Int) {
        for i in 0..<(size - 1) {
            let key = keys[i + 1]
            let value = values[i + 1]
            var j = i
            while j >= 0 && key < keys[j] {
                keys[j + 1] = keys[j]
                values[j + 1] = values[j]
                j -= 1
            }
            keys[j + 1] = key
            values[j + 1] = value
        }
    }

    private func sortByHeap(_ size: Int) {
        for i in stride(from: size >> 1, through: 1, by: -1) { sink(i, size) }
        for i in stride(from: size, through: 2, by: -1) {
            swap(0, i - 1)
            sink(1, i - 1)
        }
    }

    private func sink(_ from: Int, _ size: Int) {
        let key = keys[from - 1]
        let value = values[from - 1]
        var i = from
        while i <= size >> 1 {
            var child = 2 * i
            if child < size && keys[child - 1] < keys[child] { child += 1 }
            if key >= keys[child - 1] { break }
            keys[i - 1] = keys[child - 1]
            values[i - 1] = values[child - 1]
            i = child
        }
        keys[i - 1] = key
        values[i - 1] = value
    }

    /// Exchanges two numbers when the first one is larger.
    private func order(_ first: Int, _ second: Int) { if keys[first] > keys[second] { swap(first, second) } }

    private func swap(_ first: Int, _ second: Int) {
        let key = keys[first]
        keys[first] = keys[second]
        keys[second] = key
        let value = values[first]
        values[first] = values[second]
        values[second] = value
    }
}
