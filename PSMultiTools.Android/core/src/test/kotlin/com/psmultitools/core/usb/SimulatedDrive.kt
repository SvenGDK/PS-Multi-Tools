package com.psmultitools.core.usb

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8

/** The memory of a simulated drive. Only blocks with content take up space, so it can be as large as any real drive. Without [save] it loses new data, like the cache of a real drive. */
internal class SimulatedMedium(val blockSize: Int, val blocks: Long) {
    constructor(size: Long) : this(512, size / 512)

    private val stored = HashMap<Long, ByteArray>()
    private val cached = LinkedHashMap<Long, ByteArray>()

    val size: Long get() = blocks * blockSize

    /** Blocks that wait for [save]. */
    val unsaved: Int get() = cached.size

    fun read(block: Long): ByteArray = cached[block] ?: stored[block] ?: empty(block)

    fun write(block: Long, data: ByteArray, offset: Int) {
        cached[block] = data.copyOfRange(offset, offset + blockSize)
    }

    fun save() {
        stored += cached
        cached.clear()
    }

    /** The content that stays when the user unplugs the drive. */
    fun bytes(position: Long, count: Int): ByteArray {
        val result = ByteArray(count)
        for (i in 0 until count) {
            val at = position + i
            result[i] = (stored[at / blockSize] ?: empty(at / blockSize))[(at % blockSize).toInt()]
        }
        return result
    }

    fun put(position: Long, data: ByteArray) {
        for (i in data.indices) {
            val at = position + i
            stored.getOrPut(at / blockSize) { ByteArray(blockSize) }[(at % blockSize).toInt()] = data[i]
        }
    }

    /** Old content that is different in every block, so a missing block or one in a wrong place stands out. */
    private fun empty(block: Long) = ByteArray(blockSize) { (0xA5 xor (block * 31).toInt()).toByte() }
}

/** A slot of the simulated device. Without [medium] it is empty. */
internal class SimulatedUnit(var medium: SimulatedMedium?, val type: Int = 0, val isRemovable: Boolean = true, val maker: String = "Test    ", val model: String = "Stick 3000") {
    var isWriteProtected = false
    var tellsProtection = true

    /** The medium is ready when the clock of the device reaches this time. */
    var readyAt = 0L
    var isStopped = false
    var isLocked = false

    /** Blocks that are really there. Smaller than the medium for drives with a wrong size. */
    var realBlocks = Long.MAX_VALUE

    /** Answers to the next commands: new medium, reset and so on. */
    val news = ArrayDeque<Sense>()
    var reason = NONE

    /** Gives the reason in the format that newer standards have added. */
    var hasNewReasons = false

    /** Without a medium, it answers as if it had one without a size. */
    var hidesEmptySlot = false

    companion object {
        val NONE = Sense(0, 0)
    }
}

/** A command as the device sees it. */
internal class SeenCommand(val index: Int, val unit: Int, val code: Int, val block: Long, val blocks: Int) {
    val isWrite: Boolean get() = code == 0x2A || code == 0x8A
    val isRead: Boolean get() = code == 0x28 || code == 0x88
}

/** Ways in which real devices fail. */
internal sealed interface Fault {
    /** Takes the command and does nothing more until a reset. */
    data object Silent : Fault

    /** Reports that it has expected something else than the host. */
    data object WrongState : Fault

    /** Answers with the number of another command. */
    data object WrongTag : Fault

    /** Takes [after] bytes of the data, or sends them, and fails then. */
    class Fails(val sense: Sense, val after: Int = 0) : Fault

    /** Takes all data before it says that the command has failed. */
    class FailsLate(val sense: Sense) : Fault

    /** Says that it has left out a part of the data. */
    class Rest(val bytes: Int) : Fault

    /** Sends an empty packet after the data. */
    data object EmptyPacket : Fault

    /** Sends the result in place of the data. */
    data object NoData : Fault

    /** Stores other data than it got. */
    class Damages(val at: Int) : Fault

    /** Loses its connection after this many bytes of the data. */
    class Unplugged(val after: Int) : Fault
}

/**
 * A USB mass storage device in memory. It works with packets like a real one and is as strict as the standard allows. [violations] lists every rule that the host has broken.
 * Its clock only runs while somebody waits, so tests with slow devices are fast.
 */
internal class SimulatedDrive(val units: List<SimulatedUnit>, override val packetSize: Int = 512) : UsbPipes {
    constructor(medium: SimulatedMedium, packetSize: Int = 512) : this(listOf(SimulatedUnit(medium)), packetSize)

    val violations = ArrayList<String>()
    val commands = ArrayList<SeenCommand>()
    var clock = 0L
    var resets = 0
    var restarts = 0
    var closings = 0
    override var isConnected = true

    /** Decides about each command. */
    var fault: (SeenCommand) -> Fault? = { null }

    /** Null for devices that refuse the question. */
    var lastUnit: Int? = units.size - 1

    /** Says for every command that it has left out all data. */
    var countsWrong = false
    var signature = 0x53425355
    var resultSize = 13

    /** True when the system tells how many bytes of a halted transfer came through, also when there were none. False when it only tells that the transfer has failed. */
    var tellsPart = true

    /** Like hosts that do not count the packets anew when the device ends a halt. They lose the next packet then. */
    var hasOldHost = false

    /** Halts the pipe for questions with less data than asked for. The standard allows both. */
    var haltsAfterShortData = true

    private enum class State { Command, Data, Silent, Broken }

    private class Upload(val command: SeenCommand, val unit: SimulatedUnit, val tag: Int, val total: Int, val fault: Fault?)

    private var state = State.Command
    private var upload: Upload? = null
    private val packets = ArrayDeque<ByteArray>()
    private var isInputHalted = false
    private var isOutputHalted = false
    private var losesInput = false
    private var losesOutput = false

    val unit: SimulatedUnit get() = units.single()
    val medium: SimulatedMedium get() = unit.medium!!

    fun pause(time: Long) {
        clock += time
    }

    fun open(operation: Operation, name: String = "Test Stick", serial: String = "0123"): UsbStorage = UsbStorage(this, operation, name, serial, ::pause)

    override fun send(data: ByteArray, offset: Int, count: Int, timeout: Int): Int {
        if (!isConnected || isOutputHalted) return UsbPipes.FAILED
        if (losesOutput) {
            // The device takes the packet for a repetition of the last one, confirms it and forgets it.
            losesOutput = false
            if (count <= packetSize) return count
        }
        return when (state) {
            State.Command -> {
                if (packets.isNotEmpty()) violations += "The host sends a command before it has read the last result."
                take(data.copyOfRange(offset, offset + count))
                count
            }
            State.Data -> receiveData(data, offset, count)
            State.Silent, State.Broken -> {
                clock += timeout
                UsbPipes.TIMED_OUT
            }
        }
    }

    override fun receive(data: ByteArray, offset: Int, count: Int, timeout: Int): Int {
        if (!isConnected || isInputHalted) return UsbPipes.FAILED
        var done = 0
        while (done < count) {
            val packet = packets.removeFirstOrNull()
            if (packet == null) {
                clock += timeout
                return UsbPipes.TIMED_OUT
            }
            if (packet === HALT) {
                isInputHalted = true
                return if (tellsPart) done else UsbPipes.FAILED
            }
            if (packet === UNPLUG) {
                isConnected = false
                return UsbPipes.FAILED
            }
            if (losesInput) {
                losesInput = false
                continue
            }
            if (packet.size > count - done) return UsbPipes.FAILED
            packet.copyInto(data, offset + done)
            done += packet.size
            if (packet.size < packetSize) return done
        }
        return done
    }

    override fun request(type: Int, request: Int, value: Int, data: ByteArray, timeout: Int): Int = when {
        !isConnected -> UsbPipes.FAILED
        type == 0x21 && request == 0xFF && value == 0 && data.isEmpty() -> {
            resets++
            state = State.Command
            upload = null
            packets.clear()
            0
        }
        type == 0xA1 && request == 0xFE && value == 0 && data.size == 1 -> lastUnit?.let {
            data[0] = it.toByte()
            1
        } ?: UsbPipes.FAILED
        else -> {
            violations += "Unknown request $type/$request"
            UsbPipes.FAILED
        }
    }

    override fun clearHalt(isInput: Boolean): Boolean {
        if (!isConnected) return false
        // After a command that it could not read, the device wants a reset first.
        if (state == State.Broken) return true
        val wasHalted = if (isInput) isInputHalted else isOutputHalted
        if (isInput) isInputHalted = false else isOutputHalted = false
        // The device counts from the start now. The host only does so after a real halt, and old ones not even then.
        if (!wasHalted || hasOldHost) if (isInput) losesInput = true else losesOutput = true
        return true
    }

    override fun restart(): Boolean {
        if (!isConnected) return false
        restarts++
        isInputHalted = false
        isOutputHalted = false
        losesInput = false
        losesOutput = false
        if (state != State.Broken) state = State.Command
        packets.clear()
        return true
    }

    override fun close() {
        closings++
    }

    /** Reads a wrapper with a command. */
    private fun take(data: ByteArray) {
        val length = if (data.size == 31) data.u8(14) else 0
        if (data.size != 31 || data.i32le(0) != 0x43425355 || data.u8(12) and 0x7F != 0 || data.u8(13) >= units.size || length !in 1..16 || (15 + length until 31).any { data[it] != 0.toByte() }) {
            violations += "Invalid wrapper"
            state = State.Broken
            isInputHalted = true
            isOutputHalted = true
            return
        }
        val tag = data.i32le(4)
        val wanted = data.i32le(8)
        val isInput = data.u8(12) != 0
        val command = data.copyOfRange(15, 15 + length)
        val code = command.u8(0)
        val seen = when (code) {
            0x28, 0x2A -> SeenCommand(commands.size, data.u8(13), code, command.u32be(2), command.u16be(7))
            0x88, 0x8A -> SeenCommand(commands.size, data.u8(13), code, command.i64be(2), command.i32be(10))
            else -> SeenCommand(commands.size, data.u8(13), code, 0, 0)
        }
        commands += seen
        val expectedLength = if (code < 0x20) 6 else if (code < 0x80) 10 else 16
        if (length != expectedLength) violations += "Command $code has $length bytes."
        val unit = units[data.u8(13)]
        val fault = fault(seen)
        if (fault == Fault.Silent) {
            state = State.Silent
            return
        }
        if (fault == Fault.WrongState) {
            if (wanted > 0) if (isInput) packets += HALT else isOutputHalted = true
            packets += result(tag, 0, 2)
            return
        }
        if (seen.isWrite || seen.isRead) {
            val size = unit.medium?.let { seen.blocks * it.blockSize } ?: wanted
            if (size != wanted || isInput != seen.isRead) violations += "Command $code has $wanted bytes of data, not $size."
        }
        val problem = refusal(seen, unit)
        if (problem != null) return fail(unit, tag, wanted, isInput, problem, 0)
        if (fault is Fault.Fails && !seen.isRead && !seen.isWrite) return fail(unit, tag, wanted, isInput, fault.sense, 0)
        if (seen.isWrite) {
            upload = Upload(seen, unit, tag, wanted, fault)
            state = State.Data
            if (fault is Fault.Fails && fault.after == 0) fail(unit, tag, wanted, false, fault.sense, 0)
            return
        }
        val answer = answer(seen, command, unit)
        if (answer == null) return fail(unit, tag, wanted, isInput, Sense(5, 0x2000), 0)
        reply(unit, tag, wanted, answer, fault, seen)
    }

    /** The reason why the device refuses a command now. */
    private fun refusal(seen: SeenCommand, unit: SimulatedUnit): Sense? {
        if (seen.code == 0x12 || seen.code == 0x03) return null
        unit.news.removeFirstOrNull()?.let { return it }
        val medium = unit.medium ?: return if (seen.code == 0x1E || (unit.hidesEmptySlot && seen.code in setOf(0x00, 0x25))) null else Sense(2, 0x3A00)
        if (seen.code == 0x1B) return null
        if (clock < unit.readyAt) return Sense(2, 0x0401)
        if (unit.isStopped && seen.code !in setOf(0x1A, 0x1E)) return Sense(2, 0x0402)
        if (!seen.isRead && !seen.isWrite) return null
        if (seen.block + seen.blocks > medium.blocks) violations += "The host goes beyond the end of the drive."
        if (seen.block + seen.blocks > unit.realBlocks) return Sense(5, 0x2100)
        return if (seen.isWrite && unit.isWriteProtected) Sense(7, 0x2700) else null
    }

    /** The answer to a command that brings no data. Null for commands that the device does not know. */
    private fun answer(seen: SeenCommand, command: ByteArray, unit: SimulatedUnit): ByteArray? {
        when (seen.code) {
            0x00 -> return NOTHING
            0x03 -> return reasonOf(unit).copyOf(minOf(if (unit.hasNewReasons) 8 else 18, command.u8(4)))
            0x12 -> return ByteArray(36).also {
                it[0] = unit.type.toByte()
                it[1] = if (unit.isRemovable) 0x80.toByte() else 0
                it[2] = 4
                it[4] = 31
                (unit.maker.padEnd(8) + unit.model.padEnd(16) + "1.00").toByteArray().copyInto(it, 8)
            }.copyOf(minOf(36, command.u8(4)))
            0x1A -> return byteArrayOf(3, 0, if (unit.isWriteProtected && unit.tellsProtection) 0x80.toByte() else 0, 0)
            0x1B -> {
                unit.isStopped = command[4].toInt() and 1 == 0
                if (unit.isStopped) unit.medium?.save()
                return NOTHING
            }
            0x1E -> {
                unit.isLocked = command[4].toInt() and 1 == 1
                return NOTHING
            }
            0x35 -> {
                unit.medium!!.save()
                return NOTHING
            }
        }
        val medium = unit.medium ?: return ByteArray(8)
        return when {
            seen.code == 0x25 -> ByteArray(8).also {
                it.putI32be(0, if (medium.blocks > 0xFFFFFFFFL) -1 else (medium.blocks - 1).toInt())
                it.putI32be(4, medium.blockSize)
            }
            seen.code == 0x9E && command[1].toInt() == 0x10 -> ByteArray(32).also {
                it.putI64be(0, medium.blocks - 1)
                it.putI32be(8, medium.blockSize)
            }.copyOf(minOf(32, command.i32be(10)))
            seen.isRead -> ByteArray(seen.blocks * medium.blockSize).also { for (i in 0 until seen.blocks) medium.read(seen.block + i).copyInto(it, i * medium.blockSize) }
            else -> null
        }
    }

    private fun reasonOf(unit: SimulatedUnit): ByteArray {
        val reason = unit.reason
        unit.reason = SimulatedUnit.NONE
        return ByteArray(18).also {
            it[0] = if (unit.hasNewReasons) 0x72 else 0x70
            it[if (unit.hasNewReasons) 1 else 2] = reason.key.toByte()
            if (!unit.hasNewReasons) it[7] = 10
            it.putU16be(if (unit.hasNewReasons) 2 else 12, reason.code)
        }
    }

    private fun reply(unit: SimulatedUnit, tag: Int, wanted: Int, answer: ByteArray, fault: Fault?, seen: SeenCommand) {
        if (fault is Fault.Fails) {
            queue(answer.copyOf(fault.after))
            return fail(unit, tag, wanted, true, fault.sense, fault.after)
        }
        if (fault is Fault.FailsLate) {
            queue(answer)
            unit.reason = fault.sense
            packets += result(tag, 0, 1)
            return
        }
        if (fault == Fault.NoData) {
            unit.reason = Sense(4, 0)
            packets += result(tag, wanted, 1)
            return
        }
        if (fault is Fault.Unplugged) {
            queue(answer.copyOf(fault.after / packetSize * packetSize))
            packets += UNPLUG
            return
        }
        if (answer.size > wanted) violations += "Command ${seen.code} offers room for $wanted bytes, but the answer has ${answer.size}."
        queue(answer)
        if (fault == Fault.EmptyPacket) packets += NOTHING
        val rest = wanted - answer.size
        if (rest > 0) {
            // The host has to notice the end of the data.
            if (answer.size % packetSize == 0 && !haltsAfterShortData) packets += NOTHING
            if (haltsAfterShortData) packets += HALT
        }
        packets += result(tag, if (countsWrong) maxOf(wanted, 1) else if (fault is Fault.Rest) fault.bytes else rest, 0, isOtherTag = fault == Fault.WrongTag)
    }

    private fun queue(data: ByteArray) {
        for (start in data.indices step packetSize) packets += data.copyOfRange(start, minOf(start + packetSize, data.size))
    }

    /** Ends a command early: halts the pipe of its data and gives a result. */
    private fun fail(unit: SimulatedUnit, tag: Int, wanted: Int, isInput: Boolean, sense: Sense, done: Int) {
        state = State.Command
        upload = null
        unit.reason = sense
        if (wanted > done) if (isInput) packets += HALT else isOutputHalted = true
        packets += result(tag, wanted - done, 1)
    }

    private fun receiveData(data: ByteArray, offset: Int, count: Int): Int {
        val now = upload!!
        if (count != now.total) violations += "The host sends $count bytes, not ${now.total}."
        val medium = now.unit.medium!!
        val fault = now.fault
        if (fault is Fault.Unplugged) {
            store(medium, now.command, data, offset, fault.after)
            isConnected = false
            return UsbPipes.FAILED
        }
        if (fault is Fault.Fails) {
            store(medium, now.command, data, offset, fault.after)
            fail(now.unit, now.tag, count, false, fault.sense, fault.after)
            return if (tellsPart) fault.after else UsbPipes.FAILED
        }
        state = State.Command
        upload = null
        if (fault is Fault.FailsLate) {
            now.unit.reason = fault.sense
            packets += result(now.tag, 0, 1)
            return count
        }
        store(medium, now.command, data, offset, count)
        if (fault is Fault.Damages) medium.read(now.command.block).copyOf().also { it[fault.at] = (it[fault.at] + 1).toByte() }.let { medium.write(now.command.block, it, 0) }
        packets += result(now.tag, if (countsWrong) count else if (fault is Fault.Rest) fault.bytes else 0, 0, isOtherTag = fault == Fault.WrongTag)
        return count
    }

    private fun store(medium: SimulatedMedium, command: SeenCommand, data: ByteArray, offset: Int, count: Int) {
        for (i in 0 until count / medium.blockSize) medium.write(command.block + i, data, offset + i * medium.blockSize)
    }

    private fun result(tag: Int, rest: Int, status: Int, isOtherTag: Boolean = false) = ByteArray(resultSize).also {
        it.putI32le(0, signature)
        it.putI32le(4, if (isOtherTag) tag - 1 else tag)
        it.putI32le(8, rest)
        it[12] = status.toByte()
    }

    private companion object {
        val NOTHING = ByteArray(0)

        /** Marks in the queue: from here on the pipe only gives errors, or the device is gone. */
        val HALT = ByteArray(0)
        val UNPLUG = ByteArray(0)
    }
}
