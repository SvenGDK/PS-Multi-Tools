package com.psmultitools.app

import androidx.test.ext.junit.runners.AndroidJUnit4
import com.psmultitools.app.tools.builder.ShortcutForm
import com.psmultitools.app.tools.builder.ShortcutList
import com.psmultitools.app.tools.builder.ShortcutStore
import com.psmultitools.app.tools.editors.Draft
import com.psmultitools.app.tools.editors.DraftStore
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** What the pages write down by themselves: texts that the user has not saved yet, and the list of shortcuts. */
@RunWith(AndroidJUnit4::class)
class DraftStoreTest {
    @After
    fun remove() {
        File(AppHost.context.filesDir, "drafts/$NAME.json").delete()
    }

    /** The user can come back to a page while its last text is still being written. */
    @Test
    fun aPageThatOpensAgainFindsTheLastText() {
        val store = DraftStore(NAME)
        repeat(50) { round ->
            store.write(Draft("text $round"))
            assertEquals("text $round", DraftStore(NAME).read()?.content)
        }
        store.write(null)
        assertNull(DraftStore(NAME).read())
    }

    /** Pictures that the list does not need are deleted, so it has to be the newest list. */
    @Test
    fun theNewestShortcutKeepsItsPicture() {
        val store = ShortcutStore()
        val before = store.read()
        repeat(20) { round ->
            store.write(ShortcutList(ShortcutForm("shortcut $round", icon = store.keep("icon.png", ByteArray(3)))))
            val found = ShortcutStore().read().form
            assertEquals("shortcut $round", found?.contentId)
            assertEquals(3, store.find(found!!.icon!!).size)
        }
        store.write(before)
    }

    private companion object {
        const val NAME = "draft store test"
    }
}
