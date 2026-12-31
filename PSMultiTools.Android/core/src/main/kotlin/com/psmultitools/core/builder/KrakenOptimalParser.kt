// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/**
 * Splits a half into literals and matches so that all of them together cost as little as possible.
 *
 * The parser goes through the bytes and keeps the cheapest way to each position. The prices depend on the commands themselves, so it works in short
 * pieces: when the cheapest way for a piece is clear, its commands are fixed and counted, and the next piece gets new prices.
 */
internal class KrakenOptimalParser(private val block: KrakenBlock) {
    private val data = block.data
    private val prices = KrakenPrices()
    private val last = KrakenLastDistances()

    // The way to each position: what it costs, its last command, and what lies behind the command. The start of the half has the index 0.
    private val costs = IntArray(KrakenFormat.HALF_SIZE)

    /**
     * The commands. Their distance is always the last one at the position. A second command with the same distance can follow. The bits above the
     * command are its number of literals.
     */
    private val steps = LongArray(KrakenFormat.HALF_SIZE)

    /** The second and the third last distance, and the length of the second command. It is 0 when there is none. */
    private val rests = LongArray(KrakenFormat.HALF_SIZE)

    private var start = 0
    private var end = 0
    private var limit = 0
    private var lastStart = 0

    /** The farthest position with a known way, but at least the shortest size of the piece. */
    private var reached = 0

    /** The costs up to this position belong to the current piece. */
    private var ready = 0

    /** The last position that a way with literals only does not reach as cheaply. */
    private var anchor = 0

    private val lengths = IntArray(KrakenBlock.MATCHES + 1)
    private val distances = IntArray(KrakenBlock.MATCHES + 1)

    /**
     * Splits the bytes from [start] to [end].
     * @param start The first byte that is not stored in front of the commands.
     * @param statistics Counts for the first prices. The parser adds its commands to them.
     * @param differences True when the literals will be stored as differences.
     */
    fun parse(start: Int, end: Int, statistics: KrakenStatistics, differences: Boolean, commands: KrakenCommands) {
        this.start = start
        this.end = end
        limit = end - KrakenFormat.LITERALS_AT_END
        lastStart = end - KrakenFormat.NO_START_AT_END
        prices.differences = differences
        prices.update(statistics)
        last.reset()
        costs[0] = 0
        steps[0] = KrakenCommand.of(0, 0, last.first, 0)
        rests[0] = restOf(last.second, last.third)
        commands.clear()

        var piece = start
        while (true) {
            var next = findPiece(piece)
            val isLast = next >= end - KrakenFormat.NO_START_AT_END - 2
            if (isLast) next = findEnd(maxOf(piece, anchor - 8))

            val count = commands.count
            var position = next
            while (position > piece) {
                val step = steps[position - start]
                val more = (rests[position - start] ushr MORE_LENGTH).toInt()
                if (more > 0) {
                    val literals = (step ushr MORE_LITERALS).toInt()
                    commands.add(KrakenCommand.of(literals, more, KrakenCommand.distance(step), 0))
                    position -= literals + more
                }
                commands.add(step and KrakenCommand.ALL_BITS)
                position -= KrakenCommand.literals(step) + KrakenCommand.length(step)
            }
            commands.reverse(count)
            if (isLast) return

            statistics.add(commands, count, data, piece, WEIGHT, last)
            prices.update(statistics)
            piece = next
        }
    }

    /** Finds the ways to the positions behind [piece], until one of them is clear. Returns the end of the piece. */
    private fun findPiece(piece: Int): Int {
        val farthest = ahead(piece, LONGEST_PIECE)
        reached = ahead(piece, SHORTEST_PIECE)
        ready = piece
        prepare(reached)

        val costs = costs
        val start = start
        anchor = piece
        var literals = 0 // The price of all literals behind the anchor.
        var position = piece
        while (position < lastStart) {
            if (reached > farthest) return reached
            if (position > ready) prepare(position)

            if (position != anchor) {
                literals += prices.ofLiteral(data, position - 1, KrakenCommand.distance(steps[anchor - start]))
                val cost = costs[position - start]
                if (cost != UNKNOWN && cost < costs[anchor - start] + prices.ofLiteralCount(position - anchor) + literals) {
                    anchor = position
                    literals = 0
                    if (position >= reached) return position
                }
            }

            val longest = addMatches(position, piece, literals)
            if (longest >= VERY_LONG_MATCH) {
                val target = minOf(position + longest, lastStart)
                if (costs[target - start] != UNKNOWN) {
                    anchor = target
                    literals = 0
                    if (target >= reached) return target
                    position = target
                    continue
                }
            }
            position++
        }
        return if (reached > farthest) reached else end
    }

    /** A position some bytes behind another one. Near the end of the half it is the last start of a match. */
    private fun ahead(position: Int, bytes: Int) = if (position + bytes < lastStart - KrakenFormat.NO_START_AT_END) position + bytes else lastStart

    /** Forgets the costs of the earlier piece up to [position]. */
    private fun prepare(position: Int) {
        val target = minOf(maxOf(position, ready + SHORTEST_PIECE), limit)
        costs.fill(UNKNOWN, ready + 1 - start, target + 1 - start)
        ready = target
    }

    /** Finds the cheapest end of the last command. All bytes behind it are literals. */
    private fun findEnd(from: Int): Int {
        val differences = prices.differences
        var best = from
        var lowest = UNKNOWN
        // The price of the literals up to the end. Differences depend on the last distance, so every position needs its own sum.
        var literals = if (differences) 0 else prices.ofLiterals(data, from, end - from, 0)
        for (position in from..minOf(ready, limit)) {
            val known = costs[position - start]
            if (known != UNKNOWN) {
                if (differences) literals = prices.ofLiterals(data, position, end - position, KrakenCommand.distance(steps[position - start]))
                if (known + literals < lowest) {
                    best = position
                    lowest = known + literals
                }
            }
            if (!differences) literals -= prices.ofLiteral(data, position, 0)
        }
        return best
    }

    /**
     * Tries all matches that start at a position. Returns the length of the longest one.
     * @param piece Start of the piece. The commands may not start before it.
     * @param literalsBehindAnchor Price of the literals between the anchor and the position.
     */
    private fun addMatches(position: Int, piece: Int, literalsBehindAnchor: Int): Int {
        val block = block
        val limit = limit
        val count = findMatches(position)
        var longest = 0
        var lowest = UNKNOWN

        // 0, 1 or 2 literals in front of the match, and then all of them back to the anchor.
        for (i in 0..KrakenFormat.MANY_LITERALS) {
            val literals = if (i < KrakenFormat.MANY_LITERALS) i else maxOf(i, position - anchor)
            val source = position - literals
            if (source < piece) break
            var cost = costs[source - start]
            if (cost == UNKNOWN) continue
            val rest = rests[source - start]
            val first = KrakenCommand.distance(steps[source - start])
            val second = rest.toInt() and MASK
            val third = (rest ushr BITS).toInt() and MASK
            cost += prices.ofLiteralCount(literals) + if (source == anchor) literalsBehindAnchor else prices.ofLiterals(data, source, literals, first)

            var longestKnown = 0
            var length = block.countEqual(position, first, limit)
            if (length >= 2) {
                longestKnown = length
                addMatch(position, KrakenCommand.of(literals, length, first, 0), restOf(second, third), cost, 2)
            }
            length = block.countEqual(position, second, limit)
            if (length >= 2 && length > longestKnown) {
                longestKnown = length
                addMatch(position, KrakenCommand.of(literals, length, second, 1), restOf(first, third), cost, 2)
            }
            length = block.countEqual(position, third, limit)
            if (length >= 2 && length > longestKnown) {
                longestKnown = length
                addMatch(position, KrakenCommand.of(literals, length, third, 2), restOf(first, second), cost, 2)
            }
            longest = maxOf(longest, longestKnown)
            if (longest >= VERY_LONG_MATCH) break

            // A new distance does not depend on the source, so it is only tried again from a cheaper one.
            if (cost >= lowest) continue
            lowest = cost
            for (k in 0 until count) {
                if (lengths[k] <= longestKnown) break
                val distance = distances[k]
                if (distance == first || distance == second || distance == third) continue
                longest = maxOf(longest, lengths[k])
                val command = KrakenCommand.of(literals, lengths[k], distance, KrakenFormat.NEW_DISTANCE)
                addMatch(position, command, restOf(first, second), cost + prices.ofDistance(distance), 3)
            }
        }
        return longest
    }

    /** Collects the matches of a position that have a new distance. Returns their number. */
    private fun findMatches(position: Int): Int {
        val matches = block.matches
        var count = 0
        var pair = position * KrakenBlock.NUMBERS
        val end = pair + KrakenBlock.NUMBERS
        while (pair < end && matches[pair] != 0) {
            val distance = matches[pair + 1]
            val stored = KrakenBlock.storedDistance(distance)
            val length = if (stored == distance) minOf(matches[pair], limit - position) else block.countEqual(position, stored, limit)
            pair += 2
            if (length < if (stored == distance) 3 else 4) continue
            lengths[count] = length
            distances[count++] = stored
        }

        // The smallest distance is always worth a try.
        val repeated = block.countEqual(position, KrakenFormat.SMALLEST_DISTANCE, limit)
        if (repeated >= 3) {
            lengths[count] = repeated
            distances[count++] = KrakenFormat.SMALLEST_DISTANCE
        }
        return count
    }

    /**
     * Adds the ways that use a match, also with a part of its length. Behind the whole match another one with the same distance often follows after a
     * few literals, so this pair is tried as well.
     * @param position Start of the match.
     * @param command The command with the longest match.
     * @param rest The other last distances behind the command.
     * @param cost Price of everything but the command itself.
     * @param shortest The shortest length to try.
     */
    private fun addMatch(position: Int, command: Long, rest: Long, cost: Int, shortest: Int) {
        val costs = costs
        val start = start
        val literals = KrakenCommand.literals(command)
        val length = KrakenCommand.length(command)
        val slot = KrakenCommand.slot(command)
        var end = position + length
        reach(end)

        var price: Int
        if (length < VERY_LONG_MATCH) {
            val table = prices.table
            val row = KrakenPrices.rowOf(literals, slot) - 2
            val first = position - start
            for (k in shortest..length) {
                val total = cost + table[row + k]
                if (total >= costs[first + k]) continue
                costs[first + k] = total
                steps[first + k] = command - (length - k) * KrakenCommand.LONGER
                rests[first + k] = rest
            }
            price = cost + table[row + length]
        } else {
            price = cost + prices.ofCommand(literals, length, slot)
            if (price < costs[end - start]) {
                costs[end - start] = price
                steps[end - start] = command
                rests[end - start] = rest
            }
        }

        if (end + 5 >= lastStart) return
        val data = data
        val distance = KrakenCommand.distance(command)
        val backwards = if (data[end + 2] != data[end + 2 - distance]) 0 else if (data[end + 1] != data[end + 1 - distance]) 1 else 2
        val forwards = block.countEqual(end + 3, distance, limit)
        if (backwards + forwards < 2) return
        price += prices.ofLiterals(data, end, 3 - backwards, distance) + prices.ofLiteralCount(3 - backwards) +
            prices.ofCommand(3 - backwards, backwards + forwards, 0)
        end += 3 + forwards
        reach(end)
        if (price < costs[end - start]) {
            costs[end - start] = price
            steps[end - start] = command or ((3L - backwards) shl MORE_LITERALS)
            rests[end - start] = rest or ((backwards + forwards).toLong() shl MORE_LENGTH)
        }
    }

    private fun reach(end: Int) {
        if (end <= reached) return
        reached = end
        if (end > ready) prepare(end)
    }

    private companion object {
        /** A piece has at least this many bytes. */
        const val SHORTEST_PIECE = 256

        /** A piece ends when a match goes farther than this. */
        const val LONGEST_PIECE = 4096

        /** A match of this size is only used as a whole, and the parser goes on behind it. */
        const val VERY_LONG_MATCH = KrakenPrices.LONGEST_IN_TABLE

        /** The fixed commands count twice, compared with the ones the parser starts with. */
        const val WEIGHT = 2

        /** No way to the position is known. */
        const val UNKNOWN = Int.MAX_VALUE

        const val BITS = 18
        const val MASK = (1 shl BITS) - 1
        const val MORE_LENGTH = 2 * BITS
        const val MORE_LITERALS = 56

        fun restOf(second: Int, third: Int) = second.toLong() or (third.toLong() shl BITS)
    }
}
