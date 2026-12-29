package com.psmultitools.core

import com.psmultitools.core.io.StorageEntry

/** How a job has ended. */
enum class OutcomeState {
    Good,

    /** Done, but the user has to look at something. */
    Warning,
    Bad,
}

/**
 * What a job has done, in words for the page.
 * @property files Files and folders that were created or changed.
 */
data class Outcome(val message: String, val state: OutcomeState = OutcomeState.Good, val files: List<StorageEntry> = emptyList())
