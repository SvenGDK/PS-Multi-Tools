package com.psmultitools.core.discs

import com.psmultitools.core.io.StorageEntry

/**
 * Result of a job in words for the user.
 * @property files The new files or the folder with them. The most important one comes first.
 * @property isWarning True when the user should look at something, for example at a wrong checksum.
 * @property isError True when nothing was done.
 */
class JobOutcome(val message: String, val files: List<StorageEntry> = emptyList(), val isWarning: Boolean = false, val isError: Boolean = false)

/**
 * Files that a job would replace.
 * @property paths Their paths below the output folder.
 * @property question Text for the user, who decides whether they are replaced.
 */
class ExistingFiles(val paths: List<String>, val question: String)
