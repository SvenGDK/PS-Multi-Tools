import Foundation

/// State of a running job.
struct JobProgress {
    /// Nil while the total amount is unknown.
    var fraction: Double?
    var status = ""
    /// Finished bytes, or the number of files when a job only works on names. The next part of a job counts from zero again.
    var done = 0
    var total = 0
    /// Amount and speed of a job that measures them itself, or an empty text when `status` contains them. For nil, ``SpeedMeter`` measures them.
    var amount: String?
}

/// Progress, log and cancellation of one job. Every long running function takes one. The functions block, so they belong on a worker thread.
final class Operation: @unchecked Sendable {
    private final class Shared: @unchecked Sendable {
        let onLog: ((String) -> Void)?
        let progress: StateValue<JobProgress>
        let lock = NSRecursiveLock()
        var open: [ObjectIdentifier: (resource: Closeable, count: Int)] = [:]
        var isCancelled = false
        var status = ""
        var amount: String?
        var lastFraction = -1.0
        var lastTime = 0

        init(_ onLog: ((String) -> Void)?, _ progress: StateValue<JobProgress> = StateValue(JobProgress())) {
            self.onLog = onLog
            self.progress = progress
        }
    }

    private let shared: Shared
    private let from: Double
    private let to: Double

    private init(_ shared: Shared, _ from: Double, _ to: Double) {
        self.shared = shared
        self.from = from
        self.to = to
    }

    convenience init(onLog: ((String) -> Void)? = nil) { self.init(Shared(onLog), 0, 1) }

    var progress: StateValue<JobProgress> { shared.progress }

    var isCancelled: Bool {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        return shared.isCancelled
    }

    /// Ends the job. Connections that wait for data are closed, so the job notices it at once.
    func cancel() {
        shared.lock.lock()
        shared.isCancelled = true
        let open = shared.open.values.map(\.resource)
        shared.lock.unlock()
        open.forEach { $0.close() }
    }

    func throwIfCancelled() throws {
        if isCancelled { throw CancellationException() }
    }

    /// Runs a block with something that ``cancel`` closes, and closes it at the end. An error that comes from cancelling becomes a ``CancellationException``.
    @discardableResult
    func guarded<C: Closeable, R>(_ resource: C, _ block: (C) throws -> R) throws -> R {
        defer { resource.close() }
        return try watch(resource, block)
    }

    /// Like ``guarded``, but the resource stays open for the next job.
    @discardableResult
    func watch<C: Closeable, R>(_ resource: C, _ block: (C) throws -> R) throws -> R {
        let id = ObjectIdentifier(resource)
        shared.lock.lock()
        shared.open[id] = (resource, (shared.open[id]?.count ?? 0) + 1)
        shared.lock.unlock()
        defer {
            shared.lock.lock()
            let count = (shared.open[id]?.count ?? 1) - 1
            shared.open[id] = count > 0 ? (resource, count) : nil
            shared.lock.unlock()
        }
        do {
            try throwIfCancelled()
            return try block(resource)
        } catch {
            try throwIfCancelled()
            throw error
        }
    }

    /// Runs a block with an operation that can be cancelled on its own. Progress and log are the same, and the end of this job ends the block, too.
    func branch<R>(_ block: (Operation) throws -> R) throws -> R {
        let own = Operation(Shared(shared.onLog, shared.progress), from, to)
        return try watch(CloseAction { own.cancel() }) { _ in try block(own) }
    }

    /// Adds a line to the log of the page.
    func log(_ line: String) { shared.onLog?(line) }

    /// Shows a step without known amount of work.
    func begin(_ text: String) throws {
        try throwIfCancelled()
        shared.lock.lock()
        shared.status = text
        shared.amount = nil
        shared.lastFraction = -1
        shared.lock.unlock()
        shared.progress.value = JobProgress(status: text)
    }

    /// Reports finished work. Calls are cheap: only visible changes are passed on.
    /// - Parameters:
    ///   - done: Bytes, or the number of files.
    ///   - text: The new status. Nil keeps the last one and its amount.
    ///   - amount: Belongs to the new status, see ``JobProgress/amount``.
    func report(_ done: Int, _ total: Int, text: String? = nil, amount: String? = nil) throws {
        let part = total <= 0 ? 0 : min(max(Double(done) / Double(total), 0), 1)
        let fraction = from + (to - from) * part
        let now = uptime
        shared.lock.lock()
        if shared.isCancelled {
            shared.lock.unlock()
            throw CancellationException()
        }
        if let text {
            shared.status = text
            shared.amount = amount
        }
        if text == nil && done < total && now - shared.lastTime < 60 && abs(fraction - shared.lastFraction) < 0.01 {
            shared.lock.unlock()
            return
        }
        shared.lastTime = now
        shared.lastFraction = fraction
        let progress = JobProgress(fraction: fraction, status: shared.status, done: done, total: total, amount: shared.amount)
        shared.lock.unlock()
        shared.progress.value = progress
    }

    /// A step that covers only a part of the progress bar, from 0 to 1.
    func part(_ start: Double, _ end: Double) -> Operation { Operation(shared, from + (to - from) * start, from + (to - from) * end) }

    /// Waits, but notices when the job is cancelled.
    func sleep(_ milliseconds: Int) throws {
        let end = uptime + milliseconds
        while true {
            try throwIfCancelled()
            let left = end - uptime
            if left <= 0 { return }
            Thread.sleep(forTimeInterval: Double(min(left, 100)) / 1000)
        }
    }
}
