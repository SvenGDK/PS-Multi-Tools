import Foundation

/// Runs a block for the numbers from 0 to `count` - 1 on several threads, for small amounts of work on the own one.
/// - Parameter pixels: Tells how much work it is.
func inParallel(_ count: Int, pixels: Int, _ block: (Int) -> Void) {
    if count > 1 && pixels > 1 << 14 { DispatchQueue.concurrentPerform(iterations: count, execute: block) } else { for i in 0..<count { block(i) } }
}

/// Keeps a table in memory as long as the app runs. Access through a pointer needs no counting of references, which matters for work on every pixel.
func permanentTable<T>(_ values: [T]) -> UnsafeBufferPointer<T> {
    let memory = UnsafeMutableBufferPointer<T>.allocate(capacity: values.count)
    _ = memory.initialize(from: values)
    return UnsafeBufferPointer(memory)
}
