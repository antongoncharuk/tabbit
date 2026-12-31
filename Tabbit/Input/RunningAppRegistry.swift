import AppKit
import ApplicationServices
import os

/// Per-process facts Tabbit needs on every keystroke, cached by pid:
/// bundle ID, name, `AppFamily`, and when its web accessibility was asked for.
@MainActor
final class RunningAppRegistry {
    struct AppInfo {
        var bundleID: String
        var name: String
        var family: AppFamily
    }

    static let shared = RunningAppRegistry()
    private static let logger = Logger(subsystem: "app.tabbit.Tabbit", category: "Input")

    private var apps: [pid_t: AppInfo] = [:]
    private var webRequests = WebAccessibilityRequests()
    private let askedElectronApps: AskedElectronApps
    /// The answers to the last request, for the "Not working here?" report.
    private var webAnswers: [pid_t: [AXError]] = [:]
    private var terminationObserver: NSObjectProtocol?

    init(askedElectronApps: AskedElectronApps = AskedElectronApps()) {
        self.askedElectronApps = askedElectronApps
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated { self?.forget(pid) }
        }
    }

    func info(for pid: pid_t) -> AppInfo? {
        if let cached = apps[pid] { return cached }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        let bundleID = app.bundleIdentifier ?? ""
        let info = AppInfo(
            bundleID: bundleID,
            name: app.localizedName ?? bundleID,
            family: AppCatalog.family(bundleID: bundleID, bundleURL: app.bundleURL))
        apps[pid] = info
        return info
    }

    func family(for pid: pid_t) -> AppFamily { info(for: pid)?.family ?? .native }

    /// Chromium and Electron only build their accessibility tree for assistive apps, so ask once per process, and
    /// again (now and then, see `WebAccessibilityRequests`) when the app shows that it is off.
    ///
    /// Electron understands `AXManualAccessibility`, which has no side effects the first time; a request to one that is
    /// already on reads as a screen reader, so those asked before Tabbit restarted count as asked. Chromium browsers (Chrome 159 says
    /// "unsupported"), and apps that host Chromium in another process (the new Microsoft Teams, on
    /// Edge WebView2), only react to `AXEnhancedUserInterface`, the flag VoiceOver sets. Teams and Chrome answer "not
    /// implemented" to it yet build the tree, so of that answer only "too busy" counts. The flag makes some
    /// apps animate window moves and resizes (window managers see it), so it is only the fallback, and never
    /// set on native apps, which expose their text without it.
    ///
    /// - Parameter isMissing: The app has a field's text but no geometry for it (`AXFocusReader.isGeometryOff`).
    func enableWebAccessibilityIfNeeded(pid: pid_t, isMissing: Bool = false) {
        let family = family(for: pid)
        guard family != .native else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if family == .electron, webRequests.requests[pid] == nil, askedElectronApps.contains(pid) {
            webRequests.didAsk(pid, isLost: false, now: now)
        }
        guard webRequests.shouldAsk(pid, family: family, isMissing: isMissing, now: now) else { return }
        let app = AXElement.application(pid)
        var answers = [app.set(AXExtraAttribute.manualAccessibility, to: kCFBooleanTrue)]
        if answers[0] != .success {
            answers.append(app.set(AXExtraAttribute.enhancedUserInterface, to: kCFBooleanTrue))
        }
        if family == .electron { askedElectronApps.didAsk(pid, answer: answers[0]) }
        webAnswers[pid] = answers
        webRequests.didAsk(pid, isLost: answers.last == .cannotComplete, now: now)
        Self.logger.debug("Web accessibility of \(pid): \(self.webAccessibilitySummary(pid: pid), privacy: .public)")
    }

    /// For a web app without a focused element, which is also what one looks like right after its accessibility was
    /// switched off. Chromium and Electron turn the basic part on, and nothing if it is on, when asked for the app's
    /// role; the field then shows that its text geometry is missing, and `enableWebAccessibilityIfNeeded` asks for that.
    func wakeWebAccessibility(pid: pid_t) {
        guard family(for: pid) != .native else { return }
        _ = AXElement.application(pid).string(kAXRoleAttribute)
    }

    /// The app gave an exact caret, so its web accessibility is on.
    func webAccessibilityWorked(pid: pid_t) {
        webRequests.didWork(pid)
    }

    /// The app was asked a moment ago and may not have its text boxes yet.
    func isSwitchingOnWebAccessibility(pid: pid_t) -> Bool {
        webRequests.isSwitchingOn(pid, now: ProcessInfo.processInfo.systemUptime)
    }

    /// Seconds until a browser that lost the request can be asked again; nil when it took it.
    func lostRequestWait(pid: pid_t) -> TimeInterval? {
        webRequests.lostRequestWait(pid, family: family(for: pid), now: ProcessInfo.processInfo.systemUptime)
    }

    /// For the "Not working here?" report, e.g. "asked 2 times, last 14 s ago (-25205, -25208)". The codes are the raw
    /// `AXError` of `AXManualAccessibility`, then of `AXEnhancedUserInterface` when that was needed.
    func webAccessibilitySummary(pid: pid_t) -> String {
        if family(for: pid) == .native { return "not used" }
        guard let request = webRequests.requests[pid] else { return "not asked" }
        guard let answers = webAnswers[pid] else { return "asked before Tabbit restarted" }
        let seconds = Int(max(ProcessInfo.processInfo.systemUptime - request.askedAt, 0))
        let codes = answers.map { String($0.rawValue) }.joined(separator: ", ")
        return "asked \(request.count) \(request.count == 1 ? "time" : "times"), last \(seconds) s ago (\(codes))"
    }

    private func forget(_ pid: pid_t) {
        apps[pid] = nil
        webRequests.forget(pid)
        webAnswers[pid] = nil
    }
}
