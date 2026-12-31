import MetricKit
import UIKit

/// The log files of the app, one for each day. They stay on the device until the user shares one with a report. Their texts are in English.
enum AppLog {
    private static let kept = 10
    private static let folder = AppFolders.support.appendingPathComponent("logs")
    private static let worker = DispatchQueue(label: "log")
    private static let day = formatter("yyyyMMdd")
    private static let clock = formatter("HH:mm:ss.SSS")

    private static func formatter(_ pattern: String) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = pattern
        return format
    }

    /// The newest file, nil before the first entry.
    static var newest: DiskFile? { files.first.map { DiskFile($0.path) } }

    @MainActor
    static func start() {
        NSSetUncaughtExceptionHandler { error in
            // The app ends right after this, so the entry cannot wait for the other thread.
            AppLog.write(Date(), "CRASH", "app", "The app has ended with an error: \(error.name.rawValue) \(error.reason ?? "")\n" + error.callStackSymbols.joined(separator: "\n"))
        }
        MXMetricManager.shared.add(CrashReports.shared)
        info("app", "PS Multi Tools \(AppHost.version) on \(UIDevice.current.systemName) \(UIDevice.current.systemVersion), \(deviceName)")
        worker.async { files.dropFirst(kept).forEach { try? FileManager.default.removeItem(at: $0) } }
    }

    /// The name of the model, for example "iPhone19,4".
    static var deviceName: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated + " (Simulator)" }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    static func info(_ tag: String, _ message: String, _ error: Error? = nil) { add("INFO", tag, message, error) }

    static func warn(_ tag: String, _ message: String, _ error: Error? = nil) { add("WARNING", tag, message, error) }

    static func error(_ tag: String, _ message: String, _ error: Error? = nil) { add("ERROR", tag, message, error) }

    private static func add(_ level: String, _ tag: String, _ message: String, _ error: Error?) {
        let time = Date()
        // The English words are only known for a short time.
        var text = message.components(separatedBy: "\n").map(Texts.inEnglish).joined(separator: "\n")
        var next = error
        for _ in 0..<5 {
            guard let current = next else { break }
            text += "\n  " + Texts.inEnglish(String(describing: current))
            next = (current as? IOException)?.cause ?? (current as? UserException)?.cause
        }
        worker.async { [text] in write(time, level, tag, text) }
    }

    fileprivate static func write(_ time: Date, _ level: String, _ tag: String, _ message: String) {
        let line = "\(clock.string(from: time)) \(level) \(tag): \(message)\n"
        #if DEBUG
        print(line, terminator: "")
        #endif
        let file = folder.appendingPathComponent("psmt-\(day.string(from: time)).log")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let output = fopen(file.path, "a") else { return }
        fputs(line, output)
        fclose(output)
    }

    private static var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("psmt-") }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}

/// iOS hands over the reports about crashes at a later start. They belong into the log, too.
private final class CrashReports: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReports()

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for crash in payloads.flatMap({ $0.crashDiagnostics ?? [] }) {
            AppLog.error("app", "An earlier start has ended with an error: \(crash.terminationReason ?? "") \(String(decoding: crash.callStackTree.jsonRepresentation(), as: UTF8.self).prefix(20_000))")
        }
    }
}
