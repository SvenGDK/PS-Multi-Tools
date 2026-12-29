package com.psmultitools.core.usb

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.t
import java.io.Closeable

/**
 * An open USB mass storage device. It belongs to one job and one thread, and closes its pipes at the end.
 * @param name What the device calls itself in its USB description. When it is empty, the drives give their name.
 */
class UsbStorage internal constructor(private val pipes: UsbPipes, private val operation: Operation, private val name: String, private val serial: String, pause: (Long) -> Unit) : Closeable {
    constructor(pipes: UsbPipes, operation: Operation, name: String = "", serial: String = "") : this(pipes, operation, name, serial, Thread::sleep)

    private val transport = BulkOnlyTransport(pipes, name.ifEmpty { t("USB drive") }, pause)
    private val units = HashMap<Int, ScsiUnit>()
    private val newUnit = { number: Int -> ScsiUnit(transport, number, pipes.packetSize, operation, pause) }

    /** Looks into the device and returns every drive with a medium. A card reader can have several. Fails with the reason when there is none. */
    fun drives(): List<UsbDrive> {
        val found = ArrayList<Pair<UnitInfo, UsbDrive>>()
        var problem: Exception? = null
        var hasEmptySlot = false
        for (number in 0..transport.lastUnit()) {
            val unit = unitOf(number)
            // The other types are for example the CD with programs that some sticks bring along.
            val info = unit.inquire()?.takeIf { it.type == 0 } ?: continue
            try {
                val drive = look(number, unit, info)
                if (drive != null) found += info to drive else hasEmptySlot = true
            } catch (error: UserException) {
                // The other slots may still work. When the device is gone, their first command says it again.
                problem = problem ?: error
            }
        }
        if (found.isNotEmpty()) return found.map { (info, drive) -> if (found.size == 1 || info.name.isEmpty() || info.name in drive.name) drive else drive.copy(name = "${drive.name} (${info.name})") }
        throw problem ?: if (hasEmptySlot) UserException(ScsiUnit.noCard()) else unknown()
    }

    private fun look(number: Int, unit: ScsiUnit, info: UnitInfo): UsbDrive? {
        val shown = name.ifEmpty { info.name }.ifEmpty { t("USB drive") }
        // The app never writes to hard disks and SSDs, so they do not have to start.
        if (!info.isRemovable) return UsbDrive(number, shown, serial, 0, 512, isRemovable = false)
        if (!unit.waitUntilReady()) return null
        val capacity = unit.capacity() ?: return null
        if (!capacity.isSupported) throw unknown()
        // Some drives know their write protection only after the first access.
        val volumes = DriveVolumes.idsOf(DriveSource(unit, capacity), capacity.blockSize)
        return UsbDrive(number, shown, serial, capacity.blocks * capacity.blockSize, capacity.blockSize, true, unit.isWriteProtected(), volumes)
    }

    private fun unknown() = UserException(t("This tool cannot talk to the device \"{0}\". Use another USB drive.", name.ifEmpty { t("USB drive") }))

    /** Opens a drive that [drives] has found. */
    fun open(drive: UsbDrive): DriveContent = DriveContent(unitOf(drive.unit), Capacity(drive.size / drive.blockSize, drive.blockSize), pipes)

    private fun unitOf(number: Int): ScsiUnit = units.getOrPut(number) { newUnit(number) }

    override fun close() = pipes.close()
}

/** Reads a drive at any position. The device itself only knows whole blocks. */
internal class DriveSource(private val unit: ScsiUnit, private val capacity: Capacity) : RandomSource {
    private val blockSize = capacity.blockSize

    override val size: Long get() = capacity.blocks * blockSize

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        val wanted = minOf(count.toLong(), size - position).toInt()
        val inside = (position % blockSize).toInt()
        if (inside == 0 && wanted >= blockSize) {
            val whole = wanted - wanted % blockSize
            unit.read(capacity, position / blockSize, buffer, offset, whole)
            return whole
        }
        val block = ByteArray(blockSize)
        unit.read(capacity, position / blockSize, block, 0, blockSize)
        val part = minOf(wanted, blockSize - inside)
        System.arraycopy(block, inside, buffer, offset, part)
        return part
    }
}

/** The content of an open USB drive, from its first to its last byte. Closing it saves everything and puts the drive to rest, so the user can unplug it. */
class DriveContent internal constructor(private val unit: ScsiUnit, private val capacity: Capacity, private val pipes: UsbPipes) : RandomSource by DriveSource(unit, capacity) {
    private var isSaved = true

    /** Good size for the pieces of a long transfer. A multiple of the block size. */
    val pieceSize: Int get() = unit.pieceSize

    init {
        unit.lock(true)
    }

    /** Writes whole blocks. */
    fun write(position: Long, data: ByteArray, offset: Int = 0, count: Int = data.size - offset) {
        val blockSize = capacity.blockSize
        require(position >= 0 && position % blockSize == 0L && count % blockSize == 0 && position + count <= size)
        isSaved = false
        unit.write(capacity, position / blockSize, data, offset, count)
    }

    /** Waits until the drive has stored everything. */
    fun flush() {
        unit.flush()
        isSaved = true
    }

    override fun close() {
        if (pipes.isConnected) quietly { unit.finish(isSaved) }
    }
}
