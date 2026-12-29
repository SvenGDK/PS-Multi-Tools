package com.psmultitools.core.packages

import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** What a package contains. [text] is the English name. */
enum class PackageKind(val text: String) {
    Game(mark("Game")),
    Update(mark("Update")),
    AddOn(mark("Add-on")),
    Theme(mark("Theme")),
    Other(mark("Other")),
    ;

    val label: String get() = t(text)
}
