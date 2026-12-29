package com.psmultitools.app.tools

import androidx.compose.ui.graphics.vector.ImageVector
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Headings on the tools page, in their order. */
enum class ToolGroup(private val text: String) {
    Connection(mark("Console connection")),
    Packages(mark("Packages")),
    DiscImages(mark("Disc images")),
    Editors(mark("Editors")),
    Files(mark("Files")),
    Sound(mark("Sound and pictures")),
    Drives(mark("Drives and memory cards")),
    System(mark("System files")),
    ;

    val label: String get() = t(text)
}

/**
 * Describes a tool: where it is listed, how it is found and how its page is created. The IDs are the ones of the desktop program.
 * @param title Marked text.
 * @param description Marked text: one sentence that says what the tool does.
 * @property keywords More words for the search.
 * @property accepts Files that the tool can open. It is offered when the user opens such a file.
 */
class ToolInfo(
    val id: String,
    private val title: String,
    private val description: String,
    val icon: () -> ImageVector,
    val group: ToolGroup,
    val consoles: List<ConsoleId>,
    val keywords: String = "",
    val accepts: Set<FileKind> = emptySet(),
    val create: (ToolInfo) -> Tool,
) {
    val name: String get() = t(title)

    val summary: String get() = t(description)

    val consolesText: String get() = Texts.listOf(consoles.map { it.label })
}
