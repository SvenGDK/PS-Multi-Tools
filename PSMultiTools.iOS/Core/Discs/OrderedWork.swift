import Foundation

/// Calculates on all processor cores while the calling thread reads and writes. The pieces are written in the order in which they were read.
enum OrderedWork {
    /// Pieces that are ready to work on while others are written.
    private static let sparePieces = 2

    private static let queue = DispatchQueue(label: "disc-work", qos: .userInitiated, attributes: .concurrent)

    /// A piece on its way through the threads.
    private final class Job<T> {
        let piece: T
        let end = DispatchSemaphore(value: 0)
        var error: Error?

        init(_ piece: T) { self.piece = piece }
    }

    /// - Parameters:
    ///   - create: Makes an empty piece with its buffers. Pieces are used again and again.
    ///   - read: Fills a piece on the calling thread. False when there is nothing left.
    ///   - work: Runs on the other threads.
    ///   - write: Takes a finished piece on the calling thread.
    static func process<T: AnyObject>(
        _ operation: Operation, _ create: () throws -> T, _ read: (T) throws -> Bool, _ work: (T) throws -> Void, _ write: (T) throws -> Void
    ) throws {
        try withoutActuallyEscaping(work) { work in
            let most = ProcessInfo.processInfo.activeProcessorCount + sparePieces
            let isStopped = Atomic(false)
            let running = DispatchGroup()
            // Nothing may work on the pieces any more when this function has ended.
            defer {
                isStopped.value = true
                running.wait()
            }
            var waiting: [Job<T>] = []
            var free: [T] = []
            var isAtEnd = false
            while true {
                while !isAtEnd && waiting.count < most {
                    try operation.throwIfCancelled()
                    let job = Job(try free.popLast() ?? create())
                    if try !read(job.piece) {
                        isAtEnd = true
                        break
                    }
                    waiting.append(job)
                    queue.async(group: running) {
                        do { if !isStopped.value { try work(job.piece) } } catch { job.error = error }
                        job.end.signal()
                    }
                }
                if waiting.isEmpty { return }
                let job = waiting.removeFirst()
                job.end.wait()
                if let error = job.error { throw error }
                try operation.throwIfCancelled()
                try write(job.piece)
                free.append(job.piece)
            }
        }
    }
}
