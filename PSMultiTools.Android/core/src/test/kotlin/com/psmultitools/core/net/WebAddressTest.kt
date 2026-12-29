package com.psmultitools.core.net

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WebAddressTest {
    @Test
    fun `encodes what a request must not have`() {
        val addresses = mapOf(
            "https://example.invalid/a%20b/[CEX].rar" to "https://example.invalid/a%20b/%5BCEX%5D.rar",
            " HTTP://Example.invalid:8080/K\u00E4se \uD83D\uDE00.zip#top " to "http://Example.invalid:8080/K%C3%A4se%20%F0%9F%98%80.zip",
            "https://example.invalid?a=[1]&b=100%&c=%zz%4" to "https://example.invalid?a=%5B1%5D&b=100%25&c=%25zz%254",
            "https://b\u00FCcher.invalid/{a|b}\"<>^`\\" to "https://xn--bcher-kva.invalid/%7Ba%7Cb%7D%22%3C%3E%5E%60%5C",
            "https://user@example.invalid/(a)!'*,;:@&=+\$~" to "https://user@example.invalid/(a)!'*,;:@&=+\$~",
            "http://[::1]:80/a" to "http://[::1]:80/a",
        )
        for ((text, clean) in addresses) assertEquals(clean, WebAddress.clean(text))
        for (text in listOf("", "example.invalid", "ftp://example.invalid/", "http://", "http:///a", "https:/a", "://a", "mirror:/a", "http://a b/", "http://[1/")) assertNull(text, WebAddress.clean(text))
    }

    @Test
    fun `reads server and file name`() {
        assertEquals("example.invalid", WebAddress.hostOf("https://Example.INVALID:81/a"))
        assertNull(WebAddress.hostOf("sony:ps3"))
        val names = mapOf(
            "https://example.invalid/a/b%20c.zip?d=/e" to "b c.zip", "https://example.invalid/a/" to "a", "https://example.invalid" to "", "https://example.invalid/" to "", "no address" to "",
            "https://example.invalid/%E3%82%B2%E3%83%BC%zz+%F0%9F%98%80" to "\u30B2\u30FC%zz+\uD83D\uDE00",
        )
        for ((address, name) in names) assertEquals(address, name, WebAddress.fileNameOf(address))
    }
}
