package com.psmultitools.core.install

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.PayloadSender
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Starts the receiver of the project pkg-sender on a PS5 that runs an ELF loader. With it, the PS5 installs packages without etaHEN. */
object ReceiverStarter {
    private const val PROGRAM = "ps5-receiver.elf"
    private const val START_TIME = 20_000L

    private val program: ByteArray by lazy { ReceiverStarter::class.java.getResourceAsStream(PROGRAM)!!.use { it.readBytes() } }

    /** True when the ELF loader answers. */
    fun canStart(host: String, loaderPort: Int = InstallerFinder.LOADER_PORT): Boolean = Connections.isOpen(Connections.resolve(host), loaderPort, 2500)

    /** Sends the receiver and waits until it answers. */
    fun start(host: String, operation: Operation, loaderPort: Int = InstallerFinder.LOADER_PORT, port: Int = InstallerKind.Receiver.port): FoundInstaller {
        operation.begin(t("Starting the receiver on the PS5"))
        // The loader only answers when it refuses the program.
        val answer = PayloadSender.send(host, loaderPort, PROGRAM, MemorySource(program), operation)
        if (answer.isNotBlank()) operation.log(answer.trim())
        val end = System.nanoTime() + START_TIME * 1_000_000
        while (System.nanoTime() < end) {
            InstallerFinder.webService(host, port, operation)?.takeIf { it.kind == InstallerKind.Receiver }?.let { return it }
            operation.sleep(500)
        }
        throw UserException(Texts.sentences(t("The receiver does not answer after its start. Look at the messages on the PS5 and try again."), answer.trim().ifEmpty { null }))
    }
}
