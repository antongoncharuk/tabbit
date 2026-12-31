import Foundation

/// When to ask a Chromium or Electron app to switch its web accessibility on.
///
/// It is one switch for the whole app, and any program can turn it off again (window managers and dictation tools do).
/// The app then has no focused element, or still gives a field's text and selection but a 0x0 box for every character,
/// until somebody asks again. So Tabbit asks once per process, and again when it sees that.
///
/// Chromium acts two seconds after the last request, and every request restarts that wait, so they are kept apart. When
/// asking does not help (another program keeps switching it off, or the page has no text boxes at all) the
/// gap doubles each time, until a caret is found again.
struct WebAccessibilityRequests {
    static let firstGap: TimeInterval = 5
    static let longestGap: TimeInterval = 300
    /// The first gap after a lost request, doubled each time up to the normal gap: a browser that is still starting takes
    /// none at all.
    static let lostGap: TimeInterval = 0.5

    struct Request: Equatable {
        /// Seconds on a monotonic clock (`ProcessInfo.systemUptime`).
        var askedAt: TimeInterval
        var count = 1
        var gap = WebAccessibilityRequests.firstGap
        /// The app did not answer in time. It may still act on the request once it is free.
        var isLost = false
    }

    private(set) var requests: [pid_t: Request] = [:]

    /// A lost request alone is repeated in Chromium browsers only. An Electron app probably took it late, and tells its
    /// page that a screen reader runs when it is asked while already on, so there it takes `isMissing`.
    ///
    /// - Parameter isMissing: The app shows that its text geometry is switched off.
    func shouldAsk(_ pid: pid_t, family: AppFamily, isMissing: Bool, now: TimeInterval) -> Bool {
        guard let request = requests[pid] else { return true }
        if let wait = lostRequestWait(pid, family: family, now: now) { return wait <= 0 }
        return isMissing && now >= request.askedAt + request.gap
    }

    /// Seconds until a lost request is due again, 0 or less when it is; nil when nothing was lost.
    func lostRequestWait(_ pid: pid_t, family: AppFamily, now: TimeInterval) -> TimeInterval? {
        guard let request = requests[pid], request.isLost, family == .chromiumBrowser else { return nil }
        return request.askedAt + min(Self.lostGap * pow(2, Double(request.count - 1)), request.gap) - now
    }

    mutating func didAsk(_ pid: pid_t, isLost: Bool, now: TimeInterval) {
        guard let last = requests[pid] else {
            requests[pid] = Request(askedAt: now, isLost: isLost)
            return
        }
        requests[pid] = Request(askedAt: now, count: last.count + 1, gap: min(last.gap * 2, Self.longestGap), isLost: isLost)
    }

    /// The app gave a caret, so it took the last request: a later loss is answered without delay again.
    mutating func didWork(_ pid: pid_t) {
        requests[pid]?.gap = Self.firstGap
        requests[pid]?.isLost = false
    }

    /// The app may still be switching on, so a miss says nothing yet.
    func isSwitchingOn(_ pid: pid_t, now: TimeInterval) -> Bool {
        requests[pid].map { now < $0.askedAt + Self.firstGap } ?? false
    }

    mutating func forget(_ pid: pid_t) {
        requests[pid] = nil
    }
}
