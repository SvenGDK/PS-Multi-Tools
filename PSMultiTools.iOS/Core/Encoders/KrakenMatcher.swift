// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Finds earlier places in a block that have the same bytes as a position.
///
/// The matcher adds the bytes from each position to the end of the block to a tree. A node of the tree stands for some bytes that occur at several positions, and
/// its children start with different bytes behind them. So the way down the tree gives the longest match, and the nodes on the way give shorter matches at smaller
/// distances.
///
/// The way of the next position has the same bytes without the first one. Each node remembers the node with these bytes, so the search goes on there and does not
/// start at the top again.
final class KrakenMatcher {
    /// The first bytes select a tree, so a match has at least this length.
    private static let firstBytes = 2

    /// The last bytes of a block have no matches.
    private static let bytesAtEnd = 4

    /// The shorter matches of a position have at least this length.
    private static let shortestPart = 3

    /// This many nodes on the way up learn the new position. The matches of the other ones stay farther away than needed, which saves a lot of time.
    private static let nodesToUpdate = 16

    /// Every position adds at most two children, and the lists of a node need less than four places for each child.
    private static let mostChildren = 8 * KrakenFormat.blockSize

    /// Some bytes that occur at several positions. The node 0 stands for none.
    private struct Node {
        /// The last known position of the bytes.
        var position: Int32 = 0
        /// Number of bytes.
        var length: Int32 = 0
        /// The node above this one, or 0.
        var parent: Int32 = 0
        /// The node with the same bytes without the first one, or 0 when it is not known yet.
        var shorter: Int32 = 0
        /// Place of the children in their list.
        var children: Int32 = 0
        var childCount: Int32 = 0
    }

    /// What the last position leaves for the next one.
    private struct State {
        /// Ends of the lists.
        var nodeEnd = 1
        var childEnd = 0

        /// The node to go on with.
        var next = 0
        /// The length of the last match.
        var length = 0
        /// The node that still needs its link to a shorter one.
        var unlinked = 0

        /// Where the last match was found, and the node above it.
        var foundPosition = 0
        var foundParent = 0
    }

    private let data: UnsafePointer<UInt8>
    private let matches: UnsafeMutablePointer<KrakenMatch>
    private let firstMatches: UnsafeMutablePointer<Int32>

    /// A link for each pair of first bytes, see ``link(_:_:)``.
    private let trees = UnsafeMutablePointer<Int32>.allocate(capacity: 1 << 16)
    private let nodes = UnsafeMutablePointer<Node>.allocate(capacity: KrakenFormat.blockSize + 1)
    /// The links to the children of all nodes.
    private let children = UnsafeMutablePointer<Int32>.allocate(capacity: mostChildren)

    /// - Parameters:
    ///   - data: The bytes of the block. Some more can be read behind it.
    ///   - matches: Gets the matches, see ``KrakenBlock/matches``.
    ///   - firstMatches: Gets their places, see ``KrakenBlock/firstMatches``.
    init(data: UnsafePointer<UInt8>, matches: UnsafeMutablePointer<KrakenMatch>, firstMatches: UnsafeMutablePointer<Int32>) {
        self.data = data
        self.matches = matches
        self.firstMatches = firstMatches
        nodes[0] = Node()
    }

    deinit {
        trees.deallocate()
        nodes.deallocate()
        children.deallocate()
    }

    /// Finds the matches of all positions. The first match of a position is the longest one. Each of the others is shorter and has a smaller distance. The matches
    /// can go up to the end of the block.
    func run(_ size: Int) {
        trees.update(repeating: 0, count: 1 << 16)
        var state = State()
        let end = max(0, size - Self.bytesAtEnd)
        var position = 0
        var distance = 0
        var count = 0
        while position < end {
            firstMatches[position] = Int32(truncatingIfNeeded: count)
            let length = add(position, size &- position, &state)
            distance = position &- state.foundPosition
            if length == size &- position { break }
            if length > 0 {
                matches[count] = KrakenMatch(length: Int32(truncatingIfNeeded: length), distance: Int32(truncatingIfNeeded: distance))
                count = addShorterMatches(count, position, distance, state.foundParent)
            }
            position &+= 1
        }

        // When a match goes up to the end of the block, all positions behind it have the same one.
        while position < size {
            firstMatches[position] = Int32(count)
            if position < end {
                matches[count] = KrakenMatch(length: Int32(size - position), distance: Int32(distance))
                count += 1
            }
            position += 1
        }
        firstMatches[size] = Int32(count)
    }

    /// Adds the matches of the nodes above, and tells these nodes the new position.
    /// - Parameter longest: Place of the longest match of the position.
    /// - Returns: The end of the list.
    @inline(__always)
    private func addShorterMatches(_ longest: Int, _ position: Int, _ longestDistance: Int, _ parent: Int) -> Int {
        var node = parent
        var count = longest &+ 1
        let most = longest &+ KrakenBlock.mostMatches
        var smallest = longestDistance
        var left = Self.nodesToUpdate
        while node != 0 {
            let distance = position &- Int(nodes[node].position)
            if count < most && distance < smallest {
                let length = nodes[node].length
                if length < Self.shortestPart { break }
                matches[count] = KrakenMatch(length: length, distance: Int32(truncatingIfNeeded: distance))
                smallest = distance
                count &+= 1
            }
            if left == 0 { break }
            left &-= 1
            nodes[node].position = Int32(truncatingIfNeeded: position)
            node = Int(nodes[node].parent)
        }
        return count
    }

    /// Adds the bytes from `position` to the end of the block to the tree. Returns the length of the longest match, 0 when there is none.
    /// - Parameter rest: Number of bytes from the position to the end of the block.
    @inline(__always)
    private func add(_ position: Int, _ rest: Int, _ state: inout State) -> Int {
        let bytes = data + position
        var node = state.next
        var length = Int(nodes[node].length)
        var parent = 0
        // The place of the link to the current node: either in the trees or in the links of the children.
        var place = trees + Int(UnsafeRawPointer(bytes).loadUnaligned(as: UInt16.self))
        if node == 0 {
            length = Self.firstBytes
            if place.pointee == 0 {
                place.pointee = Self.link(~position, 0)
                state.foundPosition = position
                state.length = 0
                return 0
            }
        }

        var linked = 0
        var withoutLink = 0
        let waiting = state.unlinked
        var shorter = waiting == 0 ? Int.max : Int(nodes[Int(nodes[waiting].shorter)].length)
        while true {
            if node != 0 {
                shorter = linkShorter(waiting, node, length, shorter)
                state.foundPosition = Int(nodes[node].position)
                if length == rest { return length }
                if nodes[node].shorter != 0 { linked = node } else { withoutLink = node }

                parent = node
                let value = bytes[length]
                guard let child = findChild(node, value) else {
                    addChild(node, Self.link(~position, value), &state)
                    state.unlinked = withoutLink != 0 ? withoutLink : linked
                    break
                }
                place = child
                length &+= 1
            }

            // Go on to the end of the child. The match of the position before was one byte longer, so these bytes are equal without a look at them.
            let old = Int(place.pointee &>> 8)
            let end = old < 0 ? Int.max : Int(nodes[old].length)
            let earlier = old < 0 ? ~old : Int(nodes[old].position)
            state.foundPosition = earlier
            length = min(max(length, state.length &- 1), end)
            length &+= KrakenBlock.countEqual(bytes + length, data + earlier + length, min(end, rest) &- length)
            if length < end {
                if length == rest { return length }

                // The bytes differ here, so a new node takes the place of the child.
                let added = state.nodeEnd
                state.nodeEnd &+= 1
                place.pointee = Self.link(added, UInt8(truncatingIfNeeded: place.pointee))
                if old > 0 { nodes[old].parent = Int32(truncatingIfNeeded: added) }
                nodes[added] = Node(
                    position: Int32(truncatingIfNeeded: position), length: Int32(truncatingIfNeeded: length), parent: Int32(truncatingIfNeeded: parent),
                    children: Int32(truncatingIfNeeded: state.childEnd), childCount: 2)
                children[state.childEnd] = Self.link(~position, bytes[length])
                children[state.childEnd &+ 1] = Self.link(old, data[earlier &+ length])
                state.childEnd &+= 2
                _ = linkShorter(waiting, added, length, shorter)
                state.unlinked = added
                break
            }
            node = old
        }

        state.next = Int(nodes[linked].shorter)
        state.length = length
        state.foundParent = parent
        return length
    }

    /// Gives the last node without a good link to a shorter one a new link, when the node on the way fits.
    /// - Parameter shorter: Number of bytes of the node that the link leads to so far. The result is the new number.
    @inline(__always)
    private func linkShorter(_ waiting: Int, _ node: Int, _ length: Int, _ shorter: Int) -> Int {
        if length <= shorter { return shorter }
        if length >= Int(nodes[waiting].length) { return Int.max }
        nodes[waiting].shorter = Int32(truncatingIfNeeded: node)
        return length
    }

    /// A link has the number of a node, or the complement of a position whose bytes occur only once. The lowest 8 bits are the first byte of the child.
    @inline(__always)
    private static func link(_ target: Int, _ value: UInt8) -> Int32 { Int32(truncatingIfNeeded: target &<< 8 | Int(value)) }

    /// Finds the place of the link to the child that starts with a byte.
    @inline(__always)
    private func findChild(_ node: Int, _ value: UInt8) -> UnsafeMutablePointer<Int32>? {
        var place = children + Int(nodes[node].children)
        let end = place + Int(nodes[node].childCount)
        while place < end {
            if UInt8(truncatingIfNeeded: place.pointee) == value { return place }
            place += 1
        }
        return nil
    }

    @inline(__always)
    private func addChild(_ node: Int, _ link: Int32, _ state: inout State) {
        let count = Int(nodes[node].childCount)
        // The room for the children is a power of two, so it is used up when their number is one.
        if count & (count &- 1) == 0 {
            (children + state.childEnd).update(from: children + Int(nodes[node].children), count: count)
            nodes[node].children = Int32(truncatingIfNeeded: state.childEnd)
            state.childEnd &+= 2 &* count
        }
        children[Int(nodes[node].children) &+ count] = link
        nodes[node].childCount = Int32(truncatingIfNeeded: count &+ 1)
    }
}
