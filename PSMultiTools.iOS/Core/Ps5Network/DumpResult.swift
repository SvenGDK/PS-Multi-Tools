/// What a copy from the console has saved.
struct DumpResult {
    var files = 0
    var bytes = 0
    var skipped = 0
    var failures: [FtpFailure] = []
    var notes: [String] = []

    static func += (result: inout DumpResult, more: FtpFolderResult) {
        result.files += more.files
        result.bytes += more.bytes
        result.skipped += more.skipped
        result.failures += more.failures
    }

    static func + (result: DumpResult, more: FtpFolderResult) -> DumpResult {
        var result = result
        result += more
        return result
    }

    func withNote(_ note: String) -> DumpResult {
        var result = self
        result.notes.append(note)
        return result
    }

    /// The result in words for the page.
    func toOutcome() -> Outcome {
        var texts = [t(files, "{0} file was copied ({1}).", "{0} files were copied ({1}).", files, ByteSize.format(bytes))]
        if skipped > 0 { texts.append(t(skipped, "{0} file was already complete.", "{0} files were already complete.", skipped)) }
        if !failures.isEmpty {
            let names = Texts.firstOf(failures.map { RemotePath.nameOf($0.path) })
            texts.append(t(
                failures.count, "{0} file could not be copied: {1}. The log shows the reason.",
                "{0} files could not be copied: {1}. The log shows the reasons.", failures.count, names))
        }
        return Outcome(message: Texts.sentences(texts + notes), state: failures.isEmpty && notes.isEmpty ? .good : .warning)
    }
}
