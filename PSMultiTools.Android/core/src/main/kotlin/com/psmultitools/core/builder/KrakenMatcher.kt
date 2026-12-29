// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/**
 * Finds earlier places in a block that have the same bytes as a position.
 *
 * The matcher adds the bytes from each position to the end of the block to a tree. A node of the tree stands for some bytes that occur at several
 * positions, and its children start with different bytes behind them. So the way down the tree gives the longest match, and the nodes on the way
 * give shorter matches at smaller distances.
 *
 * The way of the next position has the same bytes without the first one. Each node remembers the node with these bytes, so the search goes on there
 * and does not start at the top again.
 */
internal class KrakenMatcher(private val block: KrakenBlock) {
    /** A link for each pair of first bytes. A link is the place of a node in [nodes], or the complement of a position whose bytes occur only once. */
    private val trees = IntArray(1 shl 16)

    /** Six numbers for each node, see the constants. The node at 0 stands for none. */
    private val nodes = IntArray(NODE_SIZE * (KrakenFormat.BLOCK_SIZE + 1))
    private var nodeEnd = NODE_SIZE

    // The first byte of each child and the link to it.
    private var childBytes = ByteArray(2 * KrakenFormat.BLOCK_SIZE)
    private var childLinks = IntArray(2 * KrakenFormat.BLOCK_SIZE)
    private var childEnd = 0

    // What the last position leaves for the next one: the node to go on with, the length of its match, and the node that still needs its link to a shorter one.
    private var next = 0
    private var lastLength = 0
    private var unlinked = 0

    // More results of add().
    private var foundPosition = 0
    private var foundParent = 0

    /**
     * Finds the matches of all positions. The first match of a position is the longest one. Each of the others is shorter and has a smaller distance.
     * The matches can go up to the end of the block.
     */
    fun run() {
        trees.fill(0)
        nodeEnd = NODE_SIZE
        childEnd = 0
        next = 0
        lastLength = 0
        unlinked = 0

        val matches = block.matches
        val size = block.size
        val end = maxOf(0, size - BYTES_AT_END)
        var position = 0
        var distance = 0
        while (position < end) {
            val pairs = position * KrakenBlock.NUMBERS
            val length = add(position)
            distance = position - foundPosition
            if (length == size - position) break
            matches[pairs] = length
            matches[pairs + 1] = distance
            if (length > 0) addShorterMatches(matches, pairs, position, foundParent)
            position++
        }

        // When a match goes up to the end of the block, all positions behind it have the same one.
        while (position < size) {
            val pairs = position * KrakenBlock.NUMBERS
            matches[pairs] = if (position < end) size - position else 0
            matches[pairs + 1] = distance
            matches[pairs + 2] = 0
            position++
        }
    }

    /** Adds the matches of the nodes above, and tells these nodes the new position. */
    private fun addShorterMatches(matches: IntArray, pairs: Int, position: Int, parent: Int) {
        val nodes = nodes
        var node = parent
        var count = 2
        var smallest = matches[pairs + 1]
        var left = NODES_TO_UPDATE
        while (node != 0) {
            val distance = position - nodes[node + POSITION]
            if (count < KrakenBlock.NUMBERS && distance < smallest) {
                val length = nodes[node + LENGTH]
                if (length < SHORTEST_PART) break
                matches[pairs + count] = length
                matches[pairs + count + 1] = distance
                smallest = distance
                count += 2
            }
            if (left-- == 0) break
            nodes[node + POSITION] = position
            node = nodes[node + PARENT]
        }
        if (count < KrakenBlock.NUMBERS) matches[pairs + count] = 0
    }

    /** Adds the bytes from [position] to the end of the block to the tree. Returns the length of the longest match, 0 when there is none. */
    private fun add(position: Int): Int {
        val nodes = nodes
        val data = block.data
        val rest = block.size - position
        var node = next
        var length = nodes[node + LENGTH]
        var parent = 0
        // The place of the link to the current node: either in the trees or in the links of the children.
        var links = trees
        var link = block.words[position] and 0xFFFF
        if (node == 0) {
            length = FIRST_BYTES
            if (links[link] == 0) {
                links[link] = position.inv()
                foundPosition = position
                lastLength = 0
                return 0
            }
        }

        var linked = 0
        var withoutLink = 0
        val waiting = unlinked
        var shorter = if (waiting == 0) Int.MAX_VALUE else nodes[nodes[waiting + SHORTER] + LENGTH]
        while (true) {
            if (node != 0) {
                shorter = linkShorter(waiting, node, length, shorter)
                foundPosition = nodes[node + POSITION]
                if (length == rest) return length
                if (nodes[node + SHORTER] != 0) linked = node else withoutLink = node

                parent = node
                val value = data[position + length]
                val child = findChild(node, value)
                if (child < 0) {
                    addChild(node, value, position.inv())
                    unlinked = if (withoutLink != 0) withoutLink else linked
                    break
                }
                links = childLinks
                link = child
                length++
            }

            // Go on to the end of the child. The match of the position before was one byte longer, so these bytes are equal without a look at them.
            val old = links[link]
            val end = if (old < 0) Int.MAX_VALUE else nodes[old + LENGTH]
            val earlier = if (old < 0) old.inv() else nodes[old + POSITION]
            foundPosition = earlier
            length = minOf(maxOf(length, lastLength - 1), end)
            length += countEqual(position + length, earlier + length, minOf(end, rest) - length)
            if (length < end) {
                if (length == rest) return length

                // The bytes differ here, so a new node takes the place of the child.
                val added = nodeEnd
                nodeEnd += NODE_SIZE
                links[link] = added
                if (old > 0) nodes[old + PARENT] = added
                nodes[added + POSITION] = position
                nodes[added + LENGTH] = length
                nodes[added + PARENT] = parent
                nodes[added + SHORTER] = 0
                nodes[added + CHILDREN] = 0
                nodes[added + CHILD_COUNT] = 0
                addChild(added, data[position + length], position.inv())
                addChild(added, data[earlier + length], old)
                linkShorter(waiting, added, length, shorter)
                unlinked = added
                break
            }
            node = old
        }

        next = nodes[linked + SHORTER]
        lastLength = length
        foundParent = parent
        return length
    }

    /**
     * Gives the last node without a good link to a shorter one a new link, when the node on the way fits.
     * @param shorter Number of bytes of the node that the link leads to so far. The result is the new number.
     */
    private fun linkShorter(waiting: Int, node: Int, length: Int, shorter: Int): Int {
        if (length <= shorter) return shorter
        if (length >= nodes[waiting + LENGTH]) return Int.MAX_VALUE
        nodes[waiting + SHORTER] = node
        return length
    }

    private fun countEqual(position: Int, earlier: Int, count: Int): Int {
        val words = block.words
        var i = 0
        while (i < count) {
            val difference = words[position + i] xor words[earlier + i]
            if (difference != 0) return minOf(i + (difference.countTrailingZeroBits() shr 3), count)
            i += 4
        }
        return count
    }

    /** Finds the child that starts with a byte. Returns the place of its link, or -1. */
    private fun findChild(node: Int, value: Byte): Int {
        val bytes = childBytes
        val start = nodes[node + CHILDREN]
        for (i in start until start + nodes[node + CHILD_COUNT]) if (bytes[i] == value) return i
        return -1
    }

    private fun addChild(node: Int, value: Byte, link: Int) {
        val count = nodes[node + CHILD_COUNT]
        // The room for the children is a power of two, so it is used up when their number is one.
        if (count == 0 || count > 1 && count and (count - 1) == 0) {
            val room = maxOf(2, 2 * count)
            if (childEnd + room > childBytes.size) {
                childBytes = childBytes.copyOf(2 * childBytes.size)
                childLinks = childLinks.copyOf(2 * childLinks.size)
            }
            val start = nodes[node + CHILDREN]
            System.arraycopy(childBytes, start, childBytes, childEnd, count)
            System.arraycopy(childLinks, start, childLinks, childEnd, count)
            nodes[node + CHILDREN] = childEnd
            childEnd += room
        }
        val place = nodes[node + CHILDREN] + count
        nodes[node + CHILD_COUNT] = count + 1
        childBytes[place] = value
        childLinks[place] = link
    }

    private companion object {
        /** The first bytes select a tree, so a match has at least this length. */
        const val FIRST_BYTES = 2

        /** The last bytes of a block have no matches. */
        const val BYTES_AT_END = 4

        /** The shorter matches of a position have at least this length. */
        const val SHORTEST_PART = 3

        /** This many nodes on the way up learn the new position. The matches of the other ones stay farther away than needed, which saves a lot of time. */
        const val NODES_TO_UPDATE = 16

        /** The last known position of the bytes. */
        const val POSITION = 0

        /** Number of bytes. */
        const val LENGTH = 1

        /** The node above this one, or 0. */
        const val PARENT = 2

        /** The node with the same bytes without the first one, or 0 when it is not known yet. */
        const val SHORTER = 3

        /** Place of the children in the lists. */
        const val CHILDREN = 4
        const val CHILD_COUNT = 5
        const val NODE_SIZE = 6
    }
}
