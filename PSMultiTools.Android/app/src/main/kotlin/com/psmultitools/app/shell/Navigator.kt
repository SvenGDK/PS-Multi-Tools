package com.psmultitools.app.shell

import androidx.compose.runtime.mutableStateListOf
import androidx.navigation3.runtime.NavKey
import com.psmultitools.core.ConsoleId
import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** A page of the app. */
@Serializable
sealed interface Page : NavKey {
    @Serializable
    data object Home : Page

    @Serializable
    data object Tools : Page

    @Serializable
    data object Downloads : Page

    @Serializable
    data object Activity : Page

    @Serializable
    data object Settings : Page

    @Serializable
    data object About : Page

    @Serializable
    data class License(val name: String) : Page

    @Serializable
    data object Search : Page

    @Serializable
    data class Console(val id: ConsoleId) : Page

    @Serializable
    data class Tool(val id: String) : Page

    @Serializable
    data class Guides(val id: ConsoleId) : Page

    /** Settings and what belongs to them. */
    val isOfSettings: Boolean get() = this == Settings || this == About || this is License
}

/** The way through the app: the last page is the visible one. */
class Navigator {
    val stack = mutableStateListOf<Page>(Page.Home)

    val current: Page get() = stack.last()

    /** The entry of the main menu that the visible page belongs to. */
    val main: Page get() = stack.lastOrNull { it in mainPages } ?: Page.Home

    fun open(page: Page) {
        if (page in mainPages) {
            openMain(page)
            return
        }
        // A page that is open already comes to the front, so no tool is twice in the list.
        stack.remove(page)
        stack += page
    }

    /** Opens a page of the main menu. The way back always ends at the start page. */
    fun openMain(page: Page) {
        val next = if (page == Page.Home) listOf(Page.Home) else listOf(Page.Home, page)
        // The visible page is replaced at once, so no page in between is drawn.
        if (stack.toList() == next) return
        stack.clear()
        stack += next
    }

    fun back() {
        if (stack.size > 1) stack.removeAt(stack.size - 1)
    }

    fun save(): String = Json.encodeToString(stack.toList())

    fun restore(text: String) {
        val pages = try {
            Json.decodeFromString<List<Page>>(text)
        } catch (_: SerializationException) {
            return
        }
        if (pages.isEmpty()) return
        stack.clear()
        stack += pages
    }

    companion object {
        val mainPages: List<Page> = listOf(Page.Home, Page.Tools, Page.Downloads, Page.Activity)
    }
}
