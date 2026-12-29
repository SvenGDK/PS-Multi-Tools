package com.psmultitools.app.tools.programs

import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.text.mark

/** Tools for programs of the PS5. */
internal fun programTools(): List<ToolInfo> = listOf(
    ToolInfo(
        "ps5.payload-builder",
        mark("Payload builder"),
        mark("Builds \"SELF decrypter\" and \"App titles\" with your settings on GitHub and restores changed icons."),
        { AppIcons.Hammer },
        ToolGroup.Connection,
        listOf(ConsoleId.PS5),
        "github actions elf app title icon restore",
        create = ::PayloadBuilderTool,
    ),
)
