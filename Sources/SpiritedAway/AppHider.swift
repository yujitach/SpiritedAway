import AppKit

/// Watches which app is frontmost and hides apps that have stayed in the
/// background longer than the configured timeout. An app that is on top on some
/// display counts as in use, even when it isn't the active one, unless
/// `Settings.hideEvenWhenFrontmost` is on.
@MainActor
final class AppHider: NSObject {
    private let settings = Settings.shared
    private let workspace = NSWorkspace.shared
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    /// When each app (by pid) was last active, or on top on some display.
    private var lastActive: [pid_t: Date] = [:]
    /// Apps spared for being on top on some display, as of the last tick.
    private var topApps: Set<pid_t> = []
    private var timer: Timer?

    override init() {
        super.init()
        let now = Date()
        // Apps already running when we start get a full timeout from now.
        for app in workspace.runningApplications {
            lastActive[app.processIdentifier] = now
        }

        let nc = workspace.notificationCenter
        nc.addObserver(self, selector: #selector(appActivationChanged(_:)),
                       name: NSWorkspace.didActivateApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(appActivationChanged(_:)),
                       name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(appActivationChanged(_:)),
                       name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(appActivationChanged(_:)),
                       name: NSWorkspace.didUnhideApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(appTerminated(_:)),
                       name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    func start() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Notifications

    @objc private func appActivationChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        lastActive[app.processIdentifier] = Date()
    }

    @objc private func appTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        lastActive[app.processIdentifier] = nil
    }

    // MARK: - Hiding

    /// Regular (Dock-visible) apps other than ourselves.
    var candidateApps: [NSRunningApplication] {
        workspace.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID && !$0.isTerminated
        }
    }

    /// Seconds until `app` gets hidden, or nil if it will not be hidden.
    func secondsUntilHidden(_ app: NSRunningApplication, now: Date = Date()) -> TimeInterval? {
        guard settings.enabled, !app.isActive, !app.isHidden,
              !topApps.contains(app.processIdentifier),
              !settings.isExcluded(app.bundleIdentifier) else { return nil }
        let since = lastActive[app.processIdentifier] ?? now
        return max(0, settings.timeout - now.timeIntervalSince(since))
    }

    private func tick() {
        let now = Date()
        if let front = workspace.frontmostApplication {
            lastActive[front.processIdentifier] = now
        }
        guard settings.enabled else { return }
        let candidates = candidateApps
        if settings.hideEvenWhenFrontmost {
            topApps = []
        } else if let top = TopApps.current(among: Set(candidates.map(\.processIdentifier))) {
            topApps = top
        }  // If the window list is unavailable, the last known answer stands.
        // An app covered by another one gets a full timeout from that moment.
        for pid in topApps { lastActive[pid] = now }
        for app in candidates {
            if let remaining = secondsUntilHidden(app, now: now), remaining <= 0 {
                app.hide()
            }
        }
    }

    /// Hide every background app right away (respecting the exclusion list),
    /// including those on top on another display.
    func hideAllInactiveNow() {
        for app in candidateApps where !app.isActive && !app.isHidden
            && !settings.isExcluded(app.bundleIdentifier) {
            app.hide()
        }
    }

    /// Restart every app's countdown, e.g. after re-enabling or changing the timeout.
    func resetCountdowns() {
        let now = Date()
        for key in lastActive.keys { lastActive[key] = now }
    }
}
