import Foundation

/// Readable texts for sizes, speeds and times.
enum ByteSize {
    /// 1536 becomes "1.50 KB". Units are based on 1024, as in the desktop program.
    static func format(_ bytes: Int) -> String {
        if bytes < 0 { return "-" + format(bytes == .min ? .max : -bytes) }
        var value = Double(bytes)
        var unit = 0
        while value >= 1024 && unit < 4 {
            value /= 1024
            unit += 1
        }
        let digits = unit == 0 || value >= 100 ? 0 : value >= 10 ? 1 : 2
        let locale = Texts.current.isRightToLeft ? Locale(identifier: "en_US") : Texts.current.locale
        // The desktop program rounds halves up, the format would take the even digit. With a locale, the system would also separate the thousands.
        let scale = [1.0, 10, 100][digits]
        let number = String(format: "%.\(digits)f", (value * scale).rounded(.toNearestOrAwayFromZero) / scale).replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
        switch unit {
        case 0: return t("{0} B", number)
        case 1: return t("{0} KB", number)
        case 2: return t("{0} MB", number)
        case 3: return t("{0} GB", number)
        default: return t("{0} TB", number)
        }
    }

    static func formatSpeed(_ bytesPerSecond: Double) -> String { t("{0}/s", format(Int(bytesPerSecond))) }

    /// Remaining time as "12 s", "3 min 05 s" or "1 h 20 min".
    static func formatTime(_ seconds: Int) -> String {
        if seconds < 60 { return t("{0} s", max(1, seconds)) }
        if seconds < 3600 { return t("{0} min {1} s", seconds / 60, String(seconds % 60).padStart(2, "0")) }
        return t("{0} h {1} min", seconds / 3600, String(seconds / 60 % 60).padStart(2, "0"))
    }
}

/// Numbers with their word, to stand alone or in a list: "5 files, 2 folders".
enum Counts {
    static func files(_ count: Int) -> String { t(count, "{0} file", "{0} files", count) }

    static func folders(_ count: Int) -> String { t(count, "{0} folder", "{0} folders", count) }

    static func bytes(_ count: Int) -> String { t(count, "{0} byte", "{0} bytes", count) }

    static func entries(_ count: Int) -> String { t(count, "{0} entry", "{0} entries", count) }
}

/// Amount, speed and remaining time of a job, measured over the last seconds.
final class SpeedMeter {
    private struct Point {
        let time: Int
        let moved: Int
        let fraction: Double
    }

    private static let smallest = 1 << 20
    private static let window = 10_000
    private var points: [Point] = []
    private var last = 0
    private var moved = 0

    /// The text for the user, for example "1.20 GB of 4.35 GB, 38.1 MB/s, 1 min 24 s left". It gets better when the calls come about once per second.
    /// The text is empty for jobs that count files and for small amounts. A job that measures these values itself keeps its own text.
    /// - Parameter now: The time in milliseconds.
    func describe(_ progress: JobProgress, now: Int = uptime) -> String {
        guard let fraction = progress.fraction else { return "" }
        if let amount = progress.amount { return amount }
        if progress.total < Self.smallest { return "" }
        // The next part of a job counts from zero again.
        if !points.isEmpty { moved += progress.done < last ? progress.done : progress.done - last }
        last = progress.done
        points.append(Point(time: now, moved: moved, fraction: fraction))
        while points.count > 2 && now - points[0].time > Self.window { points.removeFirst() }
        let first = points[0]
        let seconds = Double(now - first.time) / 1000
        let speed = seconds < 1 ? 0 : Double(moved - first.moved) / seconds
        let left = seconds < 3 || fraction <= first.fraction || fraction >= 1 ? nil : (1 - fraction) / (fraction - first.fraction) * seconds
        return Texts.listOf([
            t("{0} of {1}", ByteSize.format(progress.done), ByteSize.format(progress.total)),
            speed >= 1 ? ByteSize.formatSpeed(speed) : nil,
            left.map { t("{0} left", ByteSize.formatTime(Int($0))) },
        ])
    }
}

/// Lets a few jobs work at the same time. The others wait in the order of their start.
final class Turns: @unchecked Sendable {
    private let most: Int
    private let lock = Lock()
    private var waiting: [CountDown] = []
    private var running = 0

    init(_ most: Int) { self.most = most }

    /// Runs the work as soon as it is its turn. Cancelling also works while the job waits.
    func take<T>(_ operation: Operation, _ work: () throws -> T) throws -> T {
        let turn = CountDown()
        let hasToWait = lock.run {
            if running >= most {
                waiting.append(turn)
                return true
            }
            running += 1
            return false
        }
        if hasToWait {
            do {
                try operation.begin(t("Waiting"))
                try operation.watch(turn) { _ in
                    turn.wait()
                    try operation.throwIfCancelled()
                }
            } catch {
                // It can have been its turn at the same moment. Then the next job gets it.
                lock.run { if let index = waiting.firstIndex(where: { $0 === turn }) { waiting.remove(at: index) } else { next() } }
                throw error
            }
        }
        defer { lock.run { next() } }
        return try work()
    }

    private func next() {
        if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().countDown() }
    }
}
