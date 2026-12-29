package com.psmultitools.core.net

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.quietly
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

class ConsoleFinderTest {
    private val answer = "HTTP/1.1 200 Ok\nhost-id:1234567890AB\nhost-type:PS5\nhost-name:PS5-123\nhost-request-port:997\ndevice-discovery-protocol-version:00030010\nsystem-version:09600004\n"

    @Test
    fun `reads the answer to the discovery message`() {
        assertEquals(FoundConsole("10.0.0.7", ConsoleId.PS5, "PS5-123", "9.60"), ConsoleFinder.read(answer, "10.0.0.7"))
        assertEquals(
            FoundConsole("10.0.0.8", ConsoleId.PS4, "Wohnzimmer: PS4", "7.02", isStandby = true),
            ConsoleFinder.read("HTTP/1.1 620 Server Standby\r\nhost-type:PS4\r\nhost-name:Wohnzimmer: PS4\r\nsystem-version:07020001\r\n", "10.0.0.8"),
        )
        assertNull(ConsoleFinder.read("SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n", "10.0.0.9"))
        assertNull(ConsoleFinder.read("HTTP/1.1 200 Ok\nhost-type:TV\n", "10.0.0.9"))
    }

    @Test
    fun `lists the addresses of a network`() {
        fun network(address: String, prefix: Int) = LocalNetwork("wlan0", InetAddress.getByName(address) as Inet4Address, prefix)
        val home = network("192.168.1.250", 24)
        assertEquals("192.168.1.255", home.broadcast.hostAddress)
        assertEquals(253, home.hosts().size)
        assertEquals("192.168.1.249", home.hosts().first().hostAddress)
        assertTrue(home.contains(InetAddress.getByName("192.168.1.1")) && !home.contains(InetAddress.getByName("192.168.2.1")))
        assertEquals(1021, network("10.1.2.3", 8).hosts().size)
        assertEquals(1, network("10.1.2.1", 30).hosts().size)
    }

    @Test
    fun `finds open ports and gives up on silent addresses`() {
        ServerSocket(0, 5, InetAddress.getByName("127.0.0.1")).use { server ->
            val open = CopyOnWriteArrayList<Int>()
            val done = CopyOnWriteArrayList<String>()
            val closed = ServerSocket(0).use { it.localPort }
            val local = InetAddress.getByName("127.0.0.1")
            // 192.0.2.0/24 is reserved for documentation, so nobody answers.
            PortSweep.run(listOf(local, InetAddress.getByName("192.0.2.1")), listOf(server.localPort, closed), 400, Operation(), { _, port -> open += port }) { done += it.hostAddress!! }
            assertEquals(listOf(server.localPort), open.toList())
            assertEquals(setOf("127.0.0.1", "192.0.2.1"), done.toSet())
        }
    }

    @Test
    fun `finds a console in every way`() {
        val discovery = DatagramSocket(null).apply { bind(InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0)) }
        val beacon = DatagramSocket(0).use { it.localPort }
        discovery.use {
            thread(isDaemon = true) {
                val packet = DatagramPacket(ByteArray(512), 512)
                quietly {
                    while (true) {
                        discovery.receive(packet)
                        val text = String(packet.data, 0, packet.length)
                        if (text == "SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n") discovery.send(DatagramPacket(answer.toByteArray(), answer.length, packet.socketAddress))
                    }
                }
            }
            TestHttpServer { TestAnswer(200, "{\"status\":\"fail\",\"error\":\"Unsupported method: use POST /api/install\"}") }.use { receiver ->
                val network = LocalNetwork("lo", InetAddress.getByName("127.0.0.2") as Inet4Address, 30)
                val ports = ConsoleFinder.Ports(mapOf(discovery.localPort to "00030010"), beacon, webMan = receiver.port, ftp = emptyList(), log = emptyList(), installer = listOf(receiver.port), timeout = 300)
                val steps = CopyOnWriteArrayList<Int>()
                // The broadcast address of this network belongs to no real device, so the message goes to the test service directly.
                val found = ConsoleFinder(listOf(network), ports).find(Operation()) { steps += it.size }
                assertEquals(ConsoleId.PS5, found.single().console)
                assertEquals("127.0.0.1", found.single().address)
                assertTrue(found.single().services.toString(), "pkg-sender receiver" in found.single().services)
                assertTrue(steps.isNotEmpty())
            }
        }
    }
}
