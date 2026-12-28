import ApplicationServices
import Darwin
import Foundation

/// The running Electron apps that were already asked to switch their web accessibility on, kept across restarts of
/// Tabbit.
///
/// Electron switches on two seconds after `AXManualAccessibility` is set, but tells its page at once whether a screen
/// reader is there, going by what is on at that moment. So the first request says no, and any later one says yes: VS
/// Code then shows "Screen reader usage detected" and changes how its editor works. Whether it is on cannot be read
/// back: the attribute stays false (Electron 43 compares the mode with one that lacks the flags it sets itself). So
/// Tabbit, which restarts with every update, remembers whom it asked.
///
/// Only process numbers and start times are stored, no app names. The start time tells a process from a later one with
/// the same number.
struct AskedElectronApps {
    static let key = "askedElectronApps"

    private let defaults: UserDefaults
    private let startTime: (pid_t) -> TimeInterval?

    init(defaults: UserDefaults = .standard, startTime: @escaping (pid_t) -> TimeInterval? = Self.startTime(of:)) {
        self.defaults = defaults
        self.startTime = startTime
    }

    func contains(_ pid: pid_t) -> Bool {
        guard let start = startTime(pid) else { return false }
        return stored[String(pid)] == start
    }

    /// Remembers an app that took the request, and drops the apps that have quit since.
    ///
    /// One that was too busy to answer may have lost it, so it is asked again after a restart of Tabbit: a question
    /// too many in VS Code is better than an app without suggestions until it quits. One that does not know the
    /// attribute (Teams) shows nothing when it is asked again.
    ///
    /// - Parameter answer: What setting `AXManualAccessibility` returned.
    func didAsk(_ pid: pid_t, answer: AXError) {
        guard answer == .success, let start = startTime(pid) else { return }
        var apps = stored.filter { entry in pid_t(entry.key).flatMap(startTime) == entry.value }
        apps[String(pid)] = start
        defaults.set(apps, forKey: Self.key)
    }

    private var stored: [String: TimeInterval] {
        defaults.dictionary(forKey: Self.key) as? [String: TimeInterval] ?? [:]
    }

    /// When a process started, in seconds since 1970; nil when there is none with this number.
    static func startTime(of pid: pid_t) -> TimeInterval? {
        guard pid > 0 else { return nil }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_starttime
        return TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000
    }
}
