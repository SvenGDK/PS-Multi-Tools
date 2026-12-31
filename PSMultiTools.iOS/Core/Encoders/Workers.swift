import Foundation
import os

/// The result of work on another thread.
final class Future<T>: @unchecked Sendable {
    private let end = CountDown()
    private let result = Atomic<Result<T, Error>?>(nil)

    fileprivate func finish(_ result: Result<T, Error>) {
        self.result.value = result
        end.countDown()
    }

    /// Waits for the result. An error of the work is thrown as it is.
    func await() throws -> T {
        end.wait()
        return try result.value!.get()
    }
}

/// Threads that calculate while the calling thread writes the results in their order.
final class Workers: Closeable, @unchecked Sendable {
    /// More threads than this are hardly faster.
    private static let mostThreads = 16

    let threads: Int
    private let queue = OperationQueue()
    private let isClosed = Atomic(false)

    init(threads: Int) {
        self.threads = threads
        queue.name = "package-builder"
        queue.maxConcurrentOperationCount = threads
        queue.qualityOfService = .userInitiated
    }

    /// The threads take the work in this order. The caller limits how much of it waits, because every piece needs memory.
    func start<T>(_ work: @escaping () throws -> T) -> Future<T> {
        let future = Future<T>()
        queue.addOperation { [isClosed] in future.finish(isClosed.value ? .failure(CancellationException()) : Result(catching: work)) }
        return future
    }

    /// Stops all work and waits for the end of it, so nothing reads a file any more.
    func close() {
        isClosed.value = true
        let end = CountDown()
        queue.addBarrierBlock { end.countDown() }
        _ = end.wait(milliseconds: 30_000)
    }

    /// Number of threads for work that needs `memory` bytes in each of them. All of them together use at most half of the memory of the app, and less when the
    /// caller itself needs very much.
    static func countFor(_ memory: Int, memoryOfCaller: Int = 0) -> Int {
        let all = memoryOfApp
        let byMemory = min(max(min(all / 2, all / 4 * 3 - memoryOfCaller) / memory, 1), mostThreads)
        return min(max(ProcessInfo.processInfo.activeProcessorCount, 1), byMemory)
    }

    /// Memory that the app can still take. The system ends an app that wants more.
    static var memoryOfApp: Int {
        #if os(iOS)
        let free = os_proc_available_memory()
        if free > 0 { return free }
        #endif
        // A Mac and its simulators have no limit.
        return Int(ProcessInfo.processInfo.physicalMemory / 4)
    }
}
