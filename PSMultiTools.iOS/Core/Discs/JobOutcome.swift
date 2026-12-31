import Foundation

/// Result of a job in words for the user.
struct JobOutcome {
    let message: String
    /// The new files or the folder with them. The most important one comes first.
    var files: [StorageEntry] = []
    /// True when the user should look at something, for example at a wrong checksum.
    var isWarning = false
    /// True when nothing was done.
    var isError = false
}

/// Files that a job would replace.
struct ExistingFiles {
    /// Their paths below the output folder.
    let paths: [String]
    /// Text for the user, who decides whether they are replaced.
    let question: String
}
