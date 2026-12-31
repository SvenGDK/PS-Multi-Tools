import Foundation

/// The results of ``Array/mapParallel(_:threads:_:)``. The threads only know this object, so none of them keeps the block after the end.
private final class ParallelWork<T, R>: @unchecked Sendable {
    private let lock = Lock()
    private let items: [T]
    private var block: ((T) throws -> R)?
    private var results: [Result<R, Error>?]
    private var next = 0

    init(_ items: [T], _ block: @escaping (T) throws -> R) {
        self.items = items
        self.block = block
        results = Array(repeating: nil, count: items.count)
    }

    func run(_ operation: Operation) {
        while let (index, block) = take() {
            let result = Result { () throws -> R in
                try operation.throwIfCancelled()
                return try block(items[index])
            }
            lock.run {
                results[index] = result
                // After an error nobody needs the other results.
                if case .failure = result { next = items.count }
            }
        }
    }

    private func take() -> (Int, (T) throws -> R)? {
        lock.run {
            guard next < items.count, let block else { return nil }
            next += 1
            return (next - 1, block)
        }
    }

    /// All results in the order of the items, or the first error.
    func finish() throws -> [R] {
        block = nil
        for case let .failure(error) in results { throw error }
        return try results.map { try $0!.get() }
    }
}

extension Array {
    /// Runs a block for all items at the same time, with at most `threads` threads, and keeps the order. For requests that mostly wait.
    func mapParallel<R>(_ operation: Operation, threads: Int = 32, _ block: (Element) throws -> R) throws -> [R] {
        if count <= 1 { return try map(block) }
        return try withoutActuallyEscaping(block) { block in
            let work = ParallelWork(self, block)
            let running = DispatchGroup()
            for _ in 0..<Swift.min(threads, count) {
                running.enter()
                startThread("Network") {
                    work.run(operation)
                    running.leave()
                }
            }
            running.wait()
            do {
                return try work.finish()
            } catch {
                try operation.throwIfCancelled()
                throw error
            }
        }
    }
}
