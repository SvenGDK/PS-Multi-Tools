// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Sorts up to 32 byte values by their counts. Values with the same count end up in the order that this way of sorting gives them. The packing tool has the same
/// order, and it decides which value gets the shorter code. That is why no other way of sorting can be used here.
struct KrakenCountSort {
    let counts: UnsafeMutablePointer<Int32>
    let values: UnsafeMutablePointer<Int32>

    /// Sorts the first `count` counts, the lowest first, and the values with them.
    func sort(_ count: Int) {
        var room = 0
        var size = count
        while size > 0 {
            room += 1
            size = size >> 1 + size >> 2
        }

        // Parts that wait. A part is sorted with a heap when there is no room left.
        var waiting: [(first: Int, last: Int)] = []
        var first = 0
        var last = count - 1
        while true {
            size = last - first + 1
            let middle = first + size >> 1
            if size > 4 && waiting.count < room {
                sortThree(first, middle, last)
                let (left, right) = divide(first, middle, last)

                // The smaller part waits.
                if last - right < left - first {
                    waiting.append((right, last))
                    last = left
                } else {
                    waiting.append((first, left))
                    first = right
                }
                continue
            }

            if size > 4 {
                sortThree(first, middle, last)
                sortWithHeap(first, size)
            } else if size > 2 {
                sortThree(first, middle, last)
                if size == 4 { insertSecond(first, last) }
            } else if size == 2 && counts[last] < counts[first] {
                swap(first, last)
            }

            guard let next = waiting.popLast() else { return }
            first = next.first
            last = next.last
        }
    }

    private func swap(_ a: Int, _ b: Int) {
        let count = counts[a]
        counts[a] = counts[b]
        counts[b] = count
        let value = values[a]
        values[a] = values[b]
        values[b] = value
    }

    private func sortThree(_ a: Int, _ b: Int, _ c: Int) {
        if counts[b] < counts[a] {
            if counts[b] >= counts[c] {
                swap(a, c)
                return
            }
            swap(a, b)
            if counts[b] >= counts[c] { swap(b, c) }
        } else if counts[c] < counts[b] {
            swap(b, c)
            if counts[b] <= counts[a] { swap(a, b) }
        }
    }

    /// Sorts the second one of four entries when the others are sorted.
    private func insertSecond(_ first: Int, _ last: Int) {
        let second = first + 1
        let third = first + 2
        if counts[third] < counts[second] {
            swap(second, third)
            if counts[third] >= counts[last] { swap(third, last) }
        } else if counts[second] < counts[first] {
            swap(first, second)
        }
    }

    /// Moves the entries below the middle one to the left and the ones above it to the right. Entries with the same count next to it are ready. Returns the end of
    /// the left part and the start of the right one.
    private func divide(_ first: Int, _ middle: Int, _ last: Int) -> (left: Int, right: Int) {
        swap(first, middle)
        var left = first
        var right = last
        while true {
            repeat { right -= 1 } while counts[first] < counts[right]
            if right <= left { break }
            repeat { left += 1 } while counts[left] < counts[first]
            if right <= left {
                left -= 1
                break
            }
            swap(left, right)
        }
        swap(first, left)

        let count = counts[left]
        right = left
        repeat { right += 1 } while right < last && counts[right] <= count
        repeat { left -= 1 } while left > first && counts[left] >= count
        return (left, right)
    }

    private func sortWithHeap(_ start: Int, _ size: Int) {
        for i in stride(from: size / 2 - 1, through: 0, by: -1) { siftDown(start, i, size) }
        for end in stride(from: size - 1, through: 1, by: -1) {
            swap(start, start + end)
            siftDown(start, 0, end)
        }
    }

    private func siftDown(_ start: Int, _ from: Int, _ size: Int) {
        var i = from
        var child = 2 * i + 1
        while child < size {
            if child + 1 < size && counts[start + child] < counts[start + child + 1] { child += 1 }
            if counts[start + i] >= counts[start + child] { return }
            swap(start + i, start + child)
            i = child
            child = 2 * i + 1
        }
    }
}
