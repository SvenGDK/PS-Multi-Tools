package com.psmultitools.core.packages

/** How a check has ended. */
enum class CheckState {
    Right,
    Warning,
    Wrong,

    /** Nothing tells whether it is right. */
    Unknown,
}

/** One line of a report. [name] is what was checked, for example a part of a package or a file. */
data class CheckLine(val state: CheckState, val name: String, val text: String)

/** What a check has found. [state] is the one of everything together, [summary] the answer in one or two sentences. */
data class CheckReport(val state: CheckState, val summary: String, val lines: List<CheckLine>)
