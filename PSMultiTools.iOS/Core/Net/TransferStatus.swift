import Foundation

/// Speed and remaining time of a transfer, measured twice per second.
final class TransferSpeed {
    private let total: Int
    private var lastTime: Int
    private var window = 0
    private var speed = 0.0
    var done = 0

    /// - Parameter lastTime: The time of the start in milliseconds.
    init(total: Int, lastTime: Int = uptime) {
        self.total = total
        self.lastTime = lastTime
    }

    /// Counts bytes that need no transfer. They do not change the speed.
    func skip(_ bytes: Int) { done += bytes }

    /// Counts finished bytes. Returns a new text such as "1.20 GB of 4.35 GB, 38.1 MB/s, 1 min 24 s left", or nil when it is not time for one yet.
    /// - Parameter now: The time in milliseconds.
    func add(_ bytes: Int, now: Int = uptime) -> String? {
        done += bytes
        window += bytes
        if now - lastTime < 500 { return nil }
        let current = Double(window) * 1000 / Double(now - lastTime)
        speed = speed <= 0 ? current : speed * 0.7 + current * 0.3
        lastTime = now
        window = 0
        let left = total > done && speed > 1 ? t("{0} left", ByteSize.formatTime(Int(Double(total - done) / speed))) : ""
        return Texts.listOf([t("{0} of {1}", ByteSize.format(min(done, total)), ByteSize.format(total)), ByteSize.formatSpeed(speed), left])
    }
}

/// Progress of one or several files that go from or to a console.
final class TransferStatus {
    let operation: Operation
    private let total: Int
    private let speed: TransferSpeed

    init(operation: Operation, total: Int) {
        self.operation = operation
        self.total = total
        speed = TransferSpeed(total: total)
    }

    var done: Int {
        get { speed.done }
        set { speed.done = newValue }
    }

    /// Counts finished bytes of the file with the given label.
    func add(_ bytes: Int, _ label: String) throws {
        let amount = speed.add(bytes)
        try operation.report(min(done, total), max(1, total), text: amount != nil ? label : nil, amount: amount)
    }

    /// Counts a file that is complete already.
    func skip(_ bytes: Int) throws {
        speed.skip(bytes)
        try operation.report(min(done, total), max(1, total))
    }
}
