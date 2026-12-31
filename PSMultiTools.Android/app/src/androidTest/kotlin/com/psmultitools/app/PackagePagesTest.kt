package com.psmultitools.app

import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.psmultitools.app.theme.AppTheme
import com.psmultitools.app.theme.ThemeChoice
import com.psmultitools.app.tools.packages.PackagePicture
import com.psmultitools.app.tools.packages.PictureViewer
import com.psmultitools.app.tools.packages.fileNameOf
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Parts of the pages about packages. */
@RunWith(AndroidJUnit4::class)
class PackagePagesTest {
    @get:Rule
    val rule = createComposeRule()

    @After
    fun finish() = Texts.use(Language.English, emptyMap())

    /** The same English word stands above the choice of what the PS3 can see. In other languages these are two words. */
    @Test
    fun theViewerHasTheWordForSharingFiles() {
        Texts.use(Language.find("de")!!, mapOf("Share" to listOf("Freigeben"), "button\u0004Share" to listOf("Teilen")))
        rule.setContent { AppTheme(ThemeChoice.Midnight) { PictureViewer(listOf(PackagePicture("icon0.png", 1) { null }), 0, {}, "", {}, {}, {}) } }
        rule.onNodeWithContentDescription("Teilen").assertIsDisplayed()
        rule.onAllNodesWithContentDescription("Freigeben").assertCountEquals(0)
    }

    @Test
    fun savedTablesHaveNamesThatAppsForFilesShow() {
        assertEquals("digests", fileNameOf(".digests"))
        assertEquals("trophy2/trophy00.ucp", fileNameOf("trophy2/trophy00.ucp"))
    }
}
