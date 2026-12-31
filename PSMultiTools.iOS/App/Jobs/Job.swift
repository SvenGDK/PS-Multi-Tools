import SwiftUI

/// What a job needs from the system while the app is in the background.
enum JobKind {
    /// Done within a few seconds.
    case short
    /// Works on files or downloads something.
    case work
    /// Exchanges data with a console.
    case console
}

enum JobState {
    case running, done, failed, cancelled
}

enum ResultState {
    case good, warning, bad, unknown

    init(_ state: OutcomeState) {
        switch state {
        case .good: self = .good
        case .warning: self = .warning
        case .bad: self = .bad
        }
    }

    var icon: AppIcon {
        switch self {
        case .good: .circleCheck
        case .warning: .triangleExclamationPoint
        case .bad: .circleExclamationPoint
        case .unknown: .circleQuestionMark
        }
    }

    @MainActor
    var color: Color {
        switch self {
        case .good: palette.ok
        case .warning: palette.warn
        case .bad: palette.bad
        case .unknown: palette.fgMuted
        }
    }
}

/// A button below a result.
struct ResultAction: Identifiable {
    let id = UUID()
    let label: String
    let icon: AppIcon
    let run: @MainActor () -> Void
}

/// One line of a report below the result.
struct ResultLine: Identifiable {
    let id = UUID()
    let state: ResultState
    let text: String
    var detail = ""
}

/// Outcome of a job as shown on the page of the tool.
struct ToolResult: Identifiable {
    let id = UUID()
    let message: String
    var state = ResultState.good
    /// Files and folders that were created.
    var files: [StorageEntry] = []
    var lines: [ResultLine] = []
    var actions: [ResultAction] = []

    init(_ message: String, state: ResultState = .good, files: [StorageEntry] = [], lines: [ResultLine] = [], actions: [ResultAction] = []) {
        self.message = message
        self.state = state
        self.files = files
        self.lines = lines
        self.actions = actions
    }

    init(_ outcome: Outcome, actions: [ResultAction] = []) { self.init(outcome.message, state: ResultState(outcome.state), files: outcome.files, actions: actions) }

    /// True for a job that has nothing to tell.
    var isEmpty: Bool { message.isEmpty && lines.isEmpty }

    func withAction(_ action: ResultAction) -> ToolResult { ToolResult(message, state: state, files: files, lines: lines, actions: actions + [action]) }
}

/// A job with its progress, log and result.
@MainActor @Observable
final class Job: Identifiable {
    let toolId: String
    let title: String
    let icon: AppIcon
    let kind: JobKind
    let log: JobLog
    let started = Date()
    @ObservationIgnored let operation: Operation

    fileprivate(set) var state = JobState.running
    fileprivate(set) var progress: JobProgress
    /// Amount, speed and remaining time. Empty when the job does not count bytes or its status contains the speed.
    fileprivate(set) var amount = ""
    fileprivate(set) var isStopping = false
    /// False for the first moment of a short job. Most of them are done before anybody could read their title, so the page does not change for them.
    fileprivate(set) var isShown: Bool
    fileprivate(set) var result: ToolResult?

    fileprivate init(_ toolId: String, _ title: String, _ icon: AppIcon, _ kind: JobKind, _ operation: Operation, _ log: JobLog) {
        self.toolId = toolId
        self.title = title
        self.icon = icon
        self.kind = kind
        self.operation = operation
        self.log = log
        isShown = kind != .short
        progress = JobProgress(status: title)
    }

    var isActive: Bool { state == .running }

    /// What the job is doing now.
    var status: String { isStopping ? t("Stopping") : progress.status }
}

/// The lines that a job writes. Very long logs lose their beginning.
@MainActor @Observable
final class JobLog {
    struct Line: Identifiable {
        let id: Int
        let text: String
    }

    private static let most = 3000
    private(set) var lines: [Line] = []
    @ObservationIgnored private nonisolated let waiting = Atomic<[String]>([])
    @ObservationIgnored private var next = 0

    nonisolated init() {}

    /// Called from any thread.
    nonisolated func add(_ line: String) {
        let isFirst = waiting.run {
            $0.append(line)
            return $0.count == 1
        }
        // Many lines within a short time are shown together.
        if isFirst { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { self.flush() } } }
    }

    func clear() {
        waiting.value = []
        lines = []
    }

    func flush() {
        let added = waiting.run {
            let all = $0
            $0 = []
            return all
        }
        if added.isEmpty { return }
        for text in added {
            lines.append(Line(id: next, text: text))
            next += 1
        }
        if lines.count > Self.most { lines.removeFirst(lines.count - Self.most) }
    }

    var isEmpty: Bool { lines.isEmpty }

    var text: String { lines.map(\.text).joined(separator: "\n") }
}

/// Runs jobs on worker threads and lists them on the page Activity. Jobs do not depend on a page: they go on when the user leaves it or folds the device.
@MainActor @Observable
final class JobCenter {
    private static let mostJobs = 60
    private static let linesInFile = 40

    /// Newest first.
    private(set) var jobs: [Job] = []

    var running: [Job] { jobs.filter(\.isActive) }

    /// Starts a job.
    /// - Parameters:
    ///   - work: Runs on a worker thread and may block. An error ends the job with its message.
    ///   - onEnd: Runs on the main thread.
    @discardableResult
    func start(_ toolId: String, _ title: String, _ icon: AppIcon, _ kind: JobKind, _ log: JobLog, onEnd: @escaping @MainActor (Job) -> Void = { _ in }, work: @escaping (Operation) throws -> ToolResult?) -> Job {
        let operation = Operation(onLog: log.add)
        let job = Job(toolId, title, icon, kind, operation, log)
        if kind != .short {
            jobs.insert(job, at: 0)
            if jobs.count > Self.mostJobs, let old = jobs.lastIndex(where: { !$0.isActive }) { jobs.remove(at: old) }
            BackgroundWork.shared.jobsChanged()
        }
        let watcher = watch(job)
        startThread(title, stackSize: 4 << 20) {
            let result = Result { try work(operation) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    watcher.cancel()
                    self.finish(job, result)
                    onEnd(job)
                }
            }
        }
        return job
    }

    /// Shows the progress a few times per second and measures the speed once per second.
    private func watch(_ job: Job) -> Task<Void, Never> {
        Task { @MainActor in
            let meter = SpeedMeter()
            var round = 0
            while !Task.isCancelled {
                let progress = job.operation.progress.value
                if (!progress.status.isEmpty || progress.fraction != nil) && (progress.fraction != job.progress.fraction || progress.status != job.progress.status || progress.done != job.progress.done) {
                    job.progress = progress
                }
                if round % 8 == 0 {
                    let amount = meter.describe(job.progress)
                    if amount != job.amount { job.amount = amount }
                    if job.kind != .short { BackgroundWork.shared.report(job) }
                }
                if round == 3 && !job.isShown { job.isShown = true }
                round += 1
                try? await Task.sleep(for: .milliseconds(125))
            }
        }
    }

    private func finish(_ job: Job, _ result: Result<ToolResult?, Error>) {
        switch result {
        case let .success(value):
            job.result = value
            job.state = value?.state == .bad ? .failed : .done
        case let .failure(error):
            if job.operation.isCancelled || error is CancellationException {
                job.log.add(t("Canceled."))
                job.result = ToolResult(job.kind == .console ? t("Canceled.") : t("Canceled. Unfinished files were removed."), state: .warning)
                job.state = .cancelled
            } else {
                let message = describe(error)
                job.log.add(t("Error: {0}", message))
                job.log.flush()
                // Errors for the user belong to normal work, everything else may be a fault of the app.
                let steps = ([job.title] + job.log.lines.suffix(Self.linesInFile).map(\.text)).joined(separator: "\n")
                if let error = error as? UserException { AppLog.info(job.toolId, steps, error.cause) } else { AppLog.error(job.toolId, steps, error) }
                job.result = ToolResult(message, state: .bad)
                job.state = .failed
            }
        }
        job.log.flush()
        // The page of the tool shows what the job has read. The list has nothing to add.
        if job.state == .done && job.result == nil { jobs.removeAll { $0 === job } }
        BackgroundWork.shared.jobsChanged()
    }

    func cancel(_ job: Job) {
        if !job.isActive { return }
        job.isStopping = true
        let operation = job.operation
        DispatchQueue.global().async { operation.cancel() }
    }

    func clearFinished() { jobs.removeAll { !$0.isActive } }
}
