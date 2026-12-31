import Foundation

/// What ``DiscConverter`` does with CUE sheets.
enum DiscConvertTask: CaseIterable {
    case export
    case merge
    case split
    case toc

    var label: String {
        switch self {
        case .export: return t("Tracks to ISO and WAV")
        case .merge: return t("Merge into one BIN")
        case .split: return t("Split into tracks")
        case .toc: return t("Create TOC")
        }
    }

    var help: String {
        switch self {
        case .export: return t("Writes every track into its own file: data as ISO, sound as WAV.")
        case .merge: return t("Joins disc images that have one BIN file per track and writes a new CUE sheet.")
        case .split: return t("Writes one BIN file per track, named as in the Redump database.")
        case .toc: return t("Writes the TOC file that the PS1 emulator of the PS4 needs next to a BIN file.")
        }
    }

    /// Text of the button that starts the task.
    var action: String {
        switch self {
        case .export: return t("Convert")
        case .merge: return t("Merge")
        case .split: return t("Split")
        case .toc: return t("Create TOC")
        }
    }
}

/// A disc image to convert.
struct DiscConvertJob {
    /// CUE sheet, or a BIN file. A BIN file without a CUE sheet counts as one data track.
    let source: StorageFile
    /// The files next to the source.
    let near: Neighbours
    /// Folder for the new files.
    let folder: StorageFolder
}

/// Converts BIN/CUE dumps: tracks to ISO and WAV, all tracks into one BIN and back, TOC for the PS4.
struct DiscConverter {
    let task: DiscConvertTask
    private let data: DataTrackOutput
    private let audio: AudioTrackOutput

    init(task: DiscConvertTask, data: DataTrackOutput = .iso, audio: AudioTrackOutput = .wave) {
        self.task = task
        self.data = data
        self.audio = audio
    }

    /// Files that the jobs would replace, nil when there are none. A sheet that cannot be read is left out here, its error comes when it is converted.
    func existing(_ jobs: [DiscConvertJob], _ operation: Operation) throws -> ExistingFiles? {
        try check()
        try operation.begin(t("Reading the file list"))
        var folders: [String: FolderIndex] = [:]
        var found: [(folder: StorageFolder, path: String)] = []
        for job in jobs {
            let names: [String]
            do {
                names = targets(try CueSheet.open(job.source, near: job.near), FileNames.stem(job.source.name), false)
            } catch let error where !(error is CancellationException) {
                continue
            }
            let index = folders[job.folder.identity] ?? FolderIndex(root: job.folder, operation: operation)
            folders[job.folder.identity] = index
            found += try index.existing(names).map { (job.folder, $0) }
        }
        guard let (folder, path) = found.first else { return nil }
        let name = path.substringAfterLast("/")
        let question: String
        if found.count == 1 {
            question = t("{0} is already in {1}.", name, path.contains("/") ? folder.location + "/" + path.substringBeforeLast("/") : folder.location)
        } else {
            question = t(
                found.count, "{0} file with one of these names already exists, for example {1}.",
                "{0} files with these names already exist, for example {1}.", found.count, name
            )
        }
        return ExistingFiles(paths: found.map(\.path), question: question)
    }

    /// Converts one or several disc images. When there are several, one that fails does not stop the others.
    /// - Parameter keepBoth: Gives the new files other names when files with their names exist. Otherwise those are replaced.
    func run(_ jobs: [DiscConvertJob], _ operation: Operation, keepBoth: Bool = false) throws -> JobOutcome {
        try check()
        var files: [StorageFile] = []
        var problems: [String] = []
        for (i, job) in jobs.enumerated() {
            if jobs.count > 1 { operation.log(job.source.name + ":") }
            do {
                files += try convert(job, keepBoth, operation.part(Double(i) / Double(jobs.count), Double(i + 1) / Double(jobs.count)))
            } catch {
                if jobs.count == 1 || error is CancellationException { throw error }
                problems.append(describe(error))
                operation.log(t("Error: {0}", problems.last))
            }
        }
        if jobs.count == 1 { return JobOutcome(message: doneText, files: files) }
        if problems.isEmpty { return JobOutcome(message: t(jobs.count, "{0} file was converted.", "{0} files were converted.", jobs.count), files: files) }
        let good = jobs.count - problems.count
        let reason = problems.count == 1 ? problems[0]
            : t(problems.count, "{0} failed. The log shows the reason.", "{0} failed. The log shows the reasons.", problems.count)
        let message = Texts.sentences(t(good, "{0} of {1} files was converted.", "{0} of {1} files were converted.", good, jobs.count), reason)
        return JobOutcome(message: message, files: files, isWarning: good > 0, isError: good == 0)
    }

    private func check() throws {
        if task == .export && data == .none && audio == .none { throw UserException(t("Choose at least one kind of tracks.")) }
    }

    private func convert(_ job: DiscConvertJob, _ keepBoth: Bool, _ operation: Operation) throws -> [StorageFile] {
        let sheet = try CueSheet.open(job.source, near: job.near)
        let stem = FileNames.stem(job.source.name)
        var name = stem
        if keepBoth {
            let index = FolderIndex(root: job.folder, operation: operation)
            var number = 2
            while try !index.existing(targets(sheet, name, true)).isEmpty {
                name = "\(stem) (\(number))"
                number += 1
            }
        }
        switch task {
        case .export: return try TrackExporter.export(sheet, job.folder, name, data, audio, operation)
        case .merge:
            if sheet.files.count == 1 { throw UserException(t("{0} already has all tracks in one BIN file.", job.source.name)) }
            let merged = try BinMerger.merge(sheet, job.folder, mergedName(name), operation)
            operation.log(t(sheet.files.count, "{0} file merged into {1}", "{0} files merged into {1}", sheet.files.count, merged.bins[0].name))
            return [merged.cue] + merged.bins
        case .split:
            if sheet.tracks.count == 1 { throw UserException(t("{0} has only one track.", job.source.name)) }
            let parts = try BinMerger.split(sheet, job.folder, name + ".cue", operation, subfolder: tracksFolder(name))
            parts.bins.forEach { operation.log($0.name) }
            return [parts.cue] + parts.bins
        case .toc:
            let toc = try job.folder.write(targets(sheet, name, keepBoth)[0], CueToc.create(sheet))
            operation.log(toc.name)
            return [toc]
        }
    }

    /// Paths of the files that a job writes.
    private func targets(_ sheet: CueSheet, _ name: String, _ keepBoth: Bool) -> [String] {
        switch task {
        case .export: return TrackExporter.targets(sheet, name, data, audio)
        case .merge: return [mergedName(name), BinMerger.binNameOf(mergedName(name))]
        case .split: return ([name + ".cue"] + sheet.tracks.map { BinMerger.trackFileName(name, $0.number, sheet.tracks.count) }).map { tracksFolder(name) + "/" + $0 }
        // The emulator looks for the name of the BIN file.
        case .toc: return [(keepBoth ? name : FileNames.stem(sheet.files[0].name)) + ".TOC"]
        }
    }

    private func mergedName(_ name: String) -> String { name + "_merged.cue" }

    private func tracksFolder(_ name: String) -> String { name + "_tracks" }

    private var doneText: String {
        switch task {
        case .export: return t("The tracks were written.")
        case .merge: return t("The tracks are in one BIN file now.")
        case .split: return t("Every track has its own BIN file now.")
        case .toc: return t("The TOC file was created. Keep it next to the BIN file.")
        }
    }
}
