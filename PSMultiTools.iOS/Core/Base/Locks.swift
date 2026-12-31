import Foundation

/// A lock around a block, for values that several threads use.
final class Lock: @unchecked Sendable {
    private let lock = NSRecursiveLock()

    @discardableResult
    func run<R>(_ block: () throws -> R) rethrows -> R {
        lock.lock()
        defer { lock.unlock() }
        return try block()
    }
}

/// A value that several threads read and change.
final class Atomic<T>: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var current: T

    init(_ value: T) { current = value }

    var value: T {
        get { run { $0 } }
        set { run { $0 = newValue } }
    }

    /// Reads and changes the value in one step.
    @discardableResult
    func run<R>(_ block: (inout T) throws -> R) rethrows -> R {
        lock.lock()
        defer { lock.unlock() }
        return try block(&current)
    }
}

extension Atomic where T == Int {
    /// Adds an amount and returns the new value.
    @discardableResult
    func add(_ amount: Int) -> Int {
        run {
            $0 += amount
            return $0
        }
    }
}

/// Lets threads wait until the number is zero.
final class CountDown: Closeable, @unchecked Sendable {
    private let condition = NSCondition()
    private var count: Int

    init(_ count: Int = 1) { self.count = count }

    func countDown() {
        condition.lock()
        if count > 0 { count -= 1 }
        if count == 0 { condition.broadcast() }
        condition.unlock()
    }

    func wait() {
        condition.lock()
        while count > 0 { condition.wait() }
        condition.unlock()
    }

    /// False when the time was over first.
    func wait(milliseconds: Int) -> Bool {
        let end = Date(timeIntervalSinceNow: Double(milliseconds) / 1000)
        condition.lock()
        defer { condition.unlock() }
        while count > 0 { if !condition.wait(until: end) { return count == 0 } }
        return true
    }

    func close() { countDown() }
}

/// A value that tells its observers about every change. Can be used from any thread.
final class StateValue<T>: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var current: T
    private var observers: [Int: (T) -> Void] = [:]
    private var next = 0

    init(_ value: T) { current = value }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return current
        }
        set { update { _ in newValue } }
    }

    func update(_ change: (T) -> T) {
        lock.lock()
        current = change(current)
        let value = current
        let all = observers.sorted { $0.key < $1.key }.map(\.value)
        lock.unlock()
        all.forEach { $0(value) }
    }

    /// Calls the block at once and after every change, on the thread of the change. Closing the result ends that.
    func observe(_ block: @escaping (T) -> Void) -> Closeable {
        lock.lock()
        let id = next
        next += 1
        observers[id] = block
        let value = current
        lock.unlock()
        block(value)
        return CloseAction { [weak self] in
            guard let self else { return }
            lock.lock()
            observers[id] = nil
            lock.unlock()
        }
    }
}

/// Runs a block on a thread of its own, for work that blocks.
@discardableResult
func startThread(_ name: String, stackSize: Int = 1 << 20, _ block: @escaping () -> Void) -> Thread {
    let thread = Thread(block: block)
    thread.name = name
    thread.stackSize = stackSize
    thread.qualityOfService = .userInitiated
    thread.start()
    return thread
}

/// The time since the start of the device in milliseconds, for measuring.
var uptime: Int { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }

/// The time in milliseconds since 1970.
var currentTime: Int { Int(Date().timeIntervalSince1970 * 1000) }
