package com.psmultitools.core.text

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test

class TextsTest {
    @After
    fun reset() = Texts.use(Language.English, emptyMap())

    @Test
    fun `knows the English words of the last texts`() {
        val texts = mapOf(
            "{0} was not found." to listOf("{0} wurde nicht gefunden."),
            "{0} file" to listOf("{0} Datei", "{0} Dateien"),
            "button\u0004Share" to listOf("Teilen"),
            "Folder" to listOf("Ordner"),
        )
        Texts.use(Language.find("de")!!, texts)
        assertEquals("Ordner", t("Folder"))
        assertEquals("Folder", Texts.inEnglish("Ordner"))
        assertEquals("Folder was not found.", Texts.inEnglish(t("{0} was not found.", t("Folder"))))
        assertEquals("2 files", Texts.inEnglish(t(2, "{0} file", "{0} files", 2)))
        assertEquals("Share", Texts.inEnglish(t(mark("button", "Share"))))
        assertEquals("Folder: 1 file, a.pkg. a.pkg was not found.", Texts.inEnglish(Texts.sentences(Texts.titled(t("Folder"), Texts.listOf(listOf(t(1, "{0} file", "{0} files", 1), "", "a.pkg."))), t("{0} was not found.", "a.pkg"))))
        assertEquals("unknown", Texts.inEnglish("unknown"))

        repeat(600) { t("{0} was not found.", it) }
        assertEquals("599 was not found.", Texts.inEnglish("599 wurde nicht gefunden."))
        // Old texts do not fill the memory.
        assertEquals("0 wurde nicht gefunden.", Texts.inEnglish("0 wurde nicht gefunden."))
    }

    @Test
    fun `lines can end after the hyphens of long words`() {
        assertEquals("manifest.json-\u200BEditor", Texts.withBreaks("manifest.json-Editor"))
        assertEquals("Open PS2-Memory-\u200BCards now", Texts.withBreaks("Open PS2-Memory-Cards now"))
        assertEquals("a\nEP0000-\u200BCUSA00000_00-0000000000000000 ", Texts.withBreaks("a\nEP0000-CUSA00000_00-0000000000000000 "))
        // Short words, numbers and dates stay in one piece.
        for (text in listOf("", "-", "PS4-Pakete", "Web-App", "2026-12-29", "SCUS-97472, SCES-01237", "a long text without hyphens", "something-new", "0123456789ab-", "PS5-Einstellungen")) assertEquals(text, Texts.withBreaks(text))
    }

    @Test
    fun `values keep their order in languages that run from right to left`() {
        val texts = listOf("5.00 MB", "Game [SLES-01234]", "/data/homebrew", "9 February 2007", "Every package has one.")
        for (text in texts) assertEquals(text, Texts.inOrder(text))

        Texts.use(Language.all.single { it.code == "ar" }, mapOf("{0} MB" to listOf("{0} MB"), "The console has the new version of {0}." to listOf("تم حفظ {0}.")))
        for (text in texts) assertEquals("\u2066$text\u2069", Texts.inOrder(text))
        assertEquals("\u2066\u20685.00\u2069 MB\u2069", Texts.inOrder(t("{0} MB", "5.00")))
        // These look right without help. Copied names and IDs have no hidden characters.
        for (text in listOf("", "SLES-01234", "Game 2.iso", "127.0.0.1", "3 / 10", "ゲーム", "المكتبة", "حجم 5.00 MB", t("The console has the new version of {0}.", "a.pkg"), "\u20665 MB\u2069")) assertEquals(text, Texts.inOrder(text))
        assertEquals("Game\n\u2066(a)\u2069\n", Texts.inOrder("Game\n(a)\n"))
        assertEquals("5.00 MB", Texts.withoutMarks(Texts.inOrder(t("{0} MB", "5.00"))))
        // Dots and slashes stay in front of extensions and paths.
        val sentence = "الامتداد .bak (.esbak) أو .66600 في /data/app، وليس game.iso أو BIN/CUE."
        val ordered = "الامتداد \u200E.bak (\u200E.esbak) أو \u200E.66600 في \u200E/data/app، وليس game.iso أو BIN/CUE."
        assertEquals(ordered, Texts.inOrder(sentence))
        assertEquals(ordered, Texts.inOrder(ordered))
        assertEquals(sentence, Texts.withoutMarks(ordered))
        val comma = Language.all.single { it.code == "ar" }.listSeparator
        val list = Texts.listOf(listOf(t("{0} MB", "5.00"), "SLES-01234", "المكتبة"))
        assertEquals("\u2066\u20685.00\u2069 MB\u2069${comma}SLES-01234${comma}المكتبة", list)
        assertEquals("5.00 MB, SLES-01234, المكتبة", Texts.inEnglish(list))
    }
}
