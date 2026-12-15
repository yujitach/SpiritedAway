import AppKit

/// Closes Finder windows that show the same folder as another Finder window
/// and have not been used for a while. Of each set of duplicates, the most
/// recently used window is always kept.
///
/// Finder is queried with AppleScript, which needs the user's permission
/// (System Settings ▸ Privacy & Security ▸ Automation). The scripting itself
/// runs on a background thread (see `FinderScripting`).
@MainActor
final class FinderWindowCloser: NSObject {
    enum Access { case unknown, granted, denied }

    nonisolated static let finderID = "com.apple.finder"

    /// Whether we may send Apple events to Finder.
    private(set) var access: Access = .unknown

    private let settings = Settings.shared
    private let scripting = FinderScripting()
    private var timer: Timer?
    private var checkingAccess = false
    private var askedForAccess = false

    /// Per Finder window id: when it was last used, and the folder it showed.
    private var lastActive: [Int: Date] = [:]
    private var lastPath: [Int: String] = [:]

    /// A Finder query is running; further requests are merged into `pending`.
    private var polling = false
    private var pending: Request?

    private struct Request {
        /// Idle limit to use instead of the setting (an explicit "close now").
        var threshold: TimeInterval?
        /// Treat Finder's front window as in use even if Finder isn't frontmost.
        var frontWindowInUse: Bool

        mutating func merge(_ other: Request) {
            if let t = other.threshold { threshold = min(threshold ?? t, t) }
            frontWindowInUse = frontWindowInUse || other.frontWindowInUse
        }
    }

    override init() {
        super.init()
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(finderActivationChanged(_:)),
                       name: NSWorkspace.didActivateApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(finderActivationChanged(_:)),
                       name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
    }

    func start() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll(Request(frontWindowInUse: false)) }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll(Request(frontWindowInUse: false))
    }

    /// Re-check permission, asking the user if they haven't decided yet.
    func requestAccess() {
        askedForAccess = false
        checkAccess()
    }

    /// Close every duplicate except the most recently used one, right away.
    /// Works even when paused or switched off.
    func closeDuplicatesNow() {
        poll(Request(threshold: 0, frontWindowInUse: false))
    }

    // MARK: - Polling

    @objc private func finderActivationChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == Self.finderID else { return }
        // Whether Finder just came to the front or just left it, its front
        // window is the one the user is using or was just using.
        poll(Request(frontWindowInUse: true))
    }

    private func poll(_ request: Request) {
        let wanted = request.threshold != nil
            || (settings.enabled && settings.closeDuplicateFinderWindows)
        guard wanted,
              !NSRunningApplication.runningApplications(withBundleIdentifier: Self.finderID).isEmpty
        else { return }
        guard access == .granted else {
            checkAccess()
            return
        }
        if polling {
            if pending == nil { pending = request } else { pending!.merge(request) }
            return
        }
        polling = true
        scripting.listWindows { [weak self] outcome in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finishPoll(request, outcome) }
            }
        }
    }

    private func finishPoll(_ request: Request, _ outcome: FinderScripting.Outcome<[FinderWindow]>) {
        polling = false
        defer {
            if let next = pending {
                pending = nil
                poll(next)
            }
        }
        switch outcome {
        case .failure(let code):
            handleError(code)
        case .success(let windows):
            process(windows, request)
        }
    }

    private func process(_ windows: [FinderWindow], _ request: Request) {
        let now = Date()
        let finderFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.finderID
        let frontInUse = request.frontWindowInUse || finderFront

        // Update when each window was last used.
        for w in windows {
            if lastPath[w.id] != w.path               // new window, or navigated elsewhere
                || (frontInUse && w.index == 0) {     // the window being used now
                lastActive[w.id] = now
            }
            lastPath[w.id] = w.path
        }
        let liveIDs = Set(windows.map(\.id))
        lastActive = lastActive.filter { liveIDs.contains($0.key) }
        lastPath = lastPath.filter { liveIDs.contains($0.key) }

        let groups = Dictionary(grouping: windows, by: \.path).filter { $0.value.count > 1 }
        finderLog.debug("\(windows.count) Finder folder windows, \(groups.count) folders with duplicates")

        // Close stale duplicates.
        let limit = request.threshold ?? settings.duplicateFinderWindowTimeout
        for (path, group) in groups {
            let url = group[0].url
            // Keep the most recently used window; on a tie, the frontmost one.
            let ranked = group.sorted {
                let a = lastActive[$0.id] ?? .distantPast, b = lastActive[$1.id] ?? .distantPast
                return a != b ? a > b : $0.index < $1.index
            }
            for w in ranked.dropFirst() {
                if finderFront && w.index == 0 { continue }
                let idle = now.timeIntervalSince(lastActive[w.id] ?? now)
                guard idle >= limit else { continue }
                finderLog.info("Closing duplicate Finder window of \(path, privacy: .public) (unused \(Int(idle)) s)")
                scripting.close(windowID: w.id, ifShowing: url) { [weak self] outcome in
                    guard case .failure(let code) = outcome else { return }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.handleError(code) }
                    }
                }
            }
        }
    }

    private func handleError(_ code: Int) {
        switch code {
        case 0:
            break  // the window list changed while we read it; the next poll will do
        case Int(errAEEventNotPermitted):
            access = .denied
            finderLog.info("Not allowed to control Finder")
        default:
            finderLog.error("Finder script failed with error \(code)")
        }
    }

    // MARK: - Permission

    private func checkAccess() {
        guard !checkingAccess else { return }
        checkingAccess = true
        let ask = !askedForAccess
        askedForAccess = true
        // Asking can block until the user answers the system prompt, so do it off the main thread.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let status = Self.permissionStatus(askUser: ask)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.checkingAccess = false
                    switch status {
                    case noErr: self.access = .granted
                    case OSStatus(errAEEventNotPermitted): self.access = .denied
                    default: break  // not decided yet, or Finder not running
                    }
                    finderLog.info("Finder automation permission status \(status)")
                    if self.access == .granted { self.poll(Request(frontWindowInUse: false)) }
                }
            }
        }
    }

    nonisolated private static func permissionStatus(askUser: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: finderID)
        return AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), askUser)
    }
}
