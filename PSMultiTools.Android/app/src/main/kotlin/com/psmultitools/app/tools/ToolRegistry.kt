package com.psmultitools.app.tools

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind

/** All tools of the app. */
class ToolRegistry(val all: List<ToolInfo>) {
    private val pages = HashMap<String, Tool>()

    init {
        require(all.distinctBy { it.id }.size == all.size) { "Two tools have the same ID." }
    }

    fun find(id: String): ToolInfo? = all.firstOrNull { it.id == id }

    fun of(console: ConsoleId): List<ToolInfo> = all.filter { console in it.consoles }

    fun accepting(kind: FileKind): List<ToolInfo> = all.filter { kind in it.accepts }

    /** The object behind the page of a tool. */
    fun page(info: ToolInfo): Tool = pages.getOrPut(info.id) { info.create(info) }

    val opened: Collection<Tool> get() = pages.values
}
