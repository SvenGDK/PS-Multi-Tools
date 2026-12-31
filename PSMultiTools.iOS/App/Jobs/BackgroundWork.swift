import BackgroundTasks
import UIKit
import UserNotifications

/// Lets jobs go on while the user looks at another app, as far as iOS allows it, keeps the screen on and tells about the end of a job.
///
/// Since iOS 26, a job that the user has started goes on in the background. iOS shows its progress and lets the user stop it. Older versions give an app
/// about half a minute, then the job waits until the user comes back.
@MainActor
final class BackgroundWork {
    static let shared = BackgroundWork()
    /// Steps of the progress bar of iOS.
    private static let scale: Int64 = 1_000_000

    private var short = UIBackgroundTaskIdentifier.invalid
    /// A ``BGContinuedProcessingTask``. The type only exists since iOS 26.
    private var long: AnyObject?
    private var hasAsked = false
    private var registered: Set<String> = []
    private let isUnderTest = ProcessInfo.processInfo.arguments.contains("-KeepAwake")

    private var running: [Job] { AppHost.shared.jobs.running.filter { $0.kind != .short } }

    /// Called when a job has started or ended.
    func jobsChanged() {
        let running = running
        // The screen stays on, because iOS stops the app soon after it goes off.
        UIApplication.shared.isIdleTimerDisabled = !running.isEmpty || isUnderTest
        if running.isEmpty {
            endShort()
            endLong()
            return
        }
        if #available(iOS 26, *), UIApplication.shared.applicationState == .active { startLong(running[0]) }
    }

    /// Called when the user leaves the app.
    func leaveScreen() {
        if running.isEmpty || short != .invalid { return }
        short = UIApplication.shared.beginBackgroundTask(withName: "Jobs") { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Without a long task, iOS stops the app now.
                if self.long == nil && !self.running.isEmpty { Notifications.paused() }
                self.endShort()
            }
        }
    }

    /// Called when the user is back.
    func enterScreen() {
        endShort()
        Notifications.clear()
        jobsChanged()
    }

    private func endShort() {
        if short == .invalid { return }
        UIApplication.shared.endBackgroundTask(short)
        short = .invalid
    }

    /// Shows the progress of the first job in the window of iOS.
    func report(_ job: Job) {
        guard #available(iOS 26, *), let long = long as? BGContinuedProcessingTask, let first = running.first, first === job else { return }
        // iOS ends tasks that do not move, so jobs without a known end move a little with each report. The scale is fine enough for days.
        let done = job.progress.fraction.map { Int64($0 * Double(Self.scale)) } ?? min(long.progress.completedUnitCount + 1, Self.scale - 1)
        if done != long.progress.completedUnitCount { long.progress.completedUnitCount = done }
        let text = [job.status, job.amount].filter { !$0.isEmpty }.joined(separator: ", ")
        if long.subtitle != text || long.title != job.title { long.updateTitle(job.title, subtitle: text) }
    }

    @available(iOS 26, *)
    private func startLong(_ job: Job) {
        if long != nil { return }
        // Tools that sign the app again change its name, so the permitted name comes from the Info.plist.
        guard let allowed = (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.first, allowed.hasSuffix("*") else { return }
        let name = allowed.dropLast() + UUID().uuidString.prefix(8)
        let isKnown = BGTaskScheduler.shared.register(forTaskWithIdentifier: String(name), using: .main) { task in
            MainActor.assumeIsolated { self.runLong(task) }
        }
        if !isKnown { return }
        let request = BGContinuedProcessingTaskRequest(identifier: String(name), title: job.title, subtitle: job.status)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            AppLog.info("BackgroundWork", "iOS does not let the job go on in the background", error)
        }
    }

    @available(iOS 26, *)
    private func runLong(_ task: BGTask) {
        guard let task = task as? BGContinuedProcessingTask, !running.isEmpty, long == nil else {
            task.setTaskCompleted(success: true)
            return
        }
        long = task
        task.progress.totalUnitCount = Self.scale
        task.expirationHandler = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.long === task else { return }
                    // The user has stopped it in the window of iOS, or iOS needs the power. The job waits until the user comes back.
                    self.long = nil
                    task.setTaskCompleted(success: false)
                    if !self.running.isEmpty && UIApplication.shared.applicationState == .background { Notifications.paused() }
                }
            }
        }
        report(running[0])
    }

    private func endLong() {
        guard #available(iOS 26, *), let task = long as? BGContinuedProcessingTask else { return }
        long = nil
        task.progress.completedUnitCount = task.progress.totalUnitCount
        task.setTaskCompleted(success: true)
    }
}

/// Messages of iOS about jobs, for the time when the user looks at another app.
@MainActor
enum Notifications {
    private static let pausedId = "paused"

    /// Asks once whether the app may send messages. Without them everything works, too.
    static func ask() {
        if ProcessInfo.processInfo.arguments.contains("-NoNotifications") { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func result(_ job: Job) {
        guard let result = job.result, !result.message.isEmpty else { return }
        send(job.toolId, job.title, result.message)
    }

    static func paused() { send(pausedId, "PS Multi Tools", t("iOS has paused the job. Open the app to go on.")) }

    private static func send(_ id: String, _ title: String, _ text: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        content.sound = .default
        content.userInfo = ["tool": id]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    static func clear() { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
}
