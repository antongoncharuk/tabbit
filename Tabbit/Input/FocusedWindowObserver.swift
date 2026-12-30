import ApplicationServices

/// Tells when another window of the watched app gets the keyboard focus. A window can open without a key, a click or an
/// app switch, for example when another app opens a document.
@MainActor
final class FocusedWindowObserver {
    private let onChange: () -> Void
    private var observer: AXObserver?

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    /// Watches app `pid` in place of the one before.
    func watch(_ pid: pid_t) {
        stop()
        var created: AXObserver?
        guard AXObserverCreate(pid, focusedWindowCallback, &created) == .success, let created else { return }
        let app = AXElement.application(pid).raw
        guard AXObserverAddNotification(created, app, kAXFocusedWindowChangedNotification as CFString,
                                        Unmanaged.passUnretained(self).toOpaque()) == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
    }

    func stop() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
    }

    fileprivate func focusedWindowChanged() { onChange() }
}

private func focusedWindowCallback(
    observer: AXObserver, element: AXUIElement, notification: CFString, refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let watcher = Unmanaged<FocusedWindowObserver>.fromOpaque(refcon).takeUnretainedValue()
    // The observer's run loop source is on the main run loop, so this callback runs on the main thread.
    MainActor.assumeIsolated { watcher.focusedWindowChanged() }
}
