import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let hider = AppHider()
    private let finderCloser = FinderWindowCloser()
    private var statusItem: NSStatusItem!
    private let ghostImage = GhostIcon.make()

    private let presets: [TimeInterval] = [15, 30, 60, 120, 300, 600, 900, 1800, 3600]
    private let finderPresets: [TimeInterval] = [900, 1800, 3600, 7200, 14400, 28800, 86400]

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()
        hider.start()
        finderCloser.start()
    }

    private func updateIcon() {
        statusItem.button?.image = ghostImage
        // When paused, the ghost is drawn dimmed.
        statusItem.button?.appearsDisabled = !settings.enabled
        statusItem.button?.toolTip = settings.enabled ? "Spirited Away" : "Spirited Away (paused)"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status = settings.enabled
            ? "Hiding apps idle for \(Self.describe(settings.timeout))"
            : "Paused"
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "").isEnabled = false

        let toggle = item(settings.enabled ? "Pause" : "Resume", #selector(toggleEnabled))
        menu.addItem(toggle)
        menu.addItem(.separator())

        // Hide After ▸
        let timeoutItem = NSMenuItem(title: "Hide After", action: nil, keyEquivalent: "")
        let timeoutMenu = NSMenu()
        var matchedPreset = false
        for seconds in presets {
            let it = item(Self.describe(seconds), #selector(chooseTimeout(_:)))
            it.representedObject = seconds
            if seconds == settings.timeout { it.state = .on; matchedPreset = true }
            timeoutMenu.addItem(it)
        }
        timeoutMenu.addItem(.separator())
        let custom = item(matchedPreset ? "Custom…" : "Custom (\(Self.describe(settings.timeout)))…",
                          #selector(chooseCustomTimeout))
        if !matchedPreset { custom.state = .on }
        timeoutMenu.addItem(custom)
        timeoutItem.submenu = timeoutMenu
        menu.addItem(timeoutItem)

        // Never Hide ▸
        let excludeItem = NSMenuItem(title: "Never Hide", action: nil, keyEquivalent: "")
        excludeItem.submenu = buildExclusionMenu()
        menu.addItem(excludeItem)

        // Duplicate Finder Windows ▸
        let finderItem = NSMenuItem(title: "Duplicate Finder Windows", action: nil, keyEquivalent: "")
        finderItem.submenu = buildFinderMenu()
        menu.addItem(finderItem)

        menu.addItem(.separator())
        menu.addItem(item("Hide Inactive Apps Now", #selector(hideNow), key: "h"))
        menu.addItem(.separator())

        let login = item("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("About Spirited Away", #selector(showAbout)))
        menu.addItem(item("Quit Spirited Away", #selector(quit), key: "q"))
    }

    private func buildExclusionMenu() -> NSMenu {
        let menu = NSMenu()
        let excluded = settings.excludedBundleIDs
        let running = hider.candidateApps
            .filter { $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }

        var seen = Set<String>()
        let now = Date()
        for app in running {
            guard let id = app.bundleIdentifier, seen.insert(id).inserted else { continue }
            var title = app.localizedName ?? id
            if let remaining = hider.secondsUntilHidden(app, now: now) {
                title += "  —  hides in \(Self.countdown(remaining))"
            } else if app.isHidden {
                title += "  —  hidden"
            }
            let it = item(title, #selector(toggleExclusion(_:)))
            it.representedObject = id
            it.state = excluded.contains(id) ? .on : .off
            it.image = Self.icon(app.icon)
            menu.addItem(it)
        }

        // Excluded apps that aren't running right now.
        let notRunning = excluded.subtracting(seen).sorted()
        if !notRunning.isEmpty {
            menu.addItem(.separator())
            for id in notRunning {
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
                let it = item(name.replacingOccurrences(of: ".app", with: ""), #selector(toggleExclusion(_:)))
                it.representedObject = id
                it.state = .on
                it.image = url.map { Self.icon(NSWorkspace.shared.icon(forFile: $0.path)) } ?? nil
                menu.addItem(it)
            }
        }

        menu.addItem(.separator())
        menu.addItem(item("Add Application…", #selector(addExcludedApp)))
        return menu
    }

    private func buildFinderMenu() -> NSMenu {
        let menu = NSMenu()
        let toggle = item("Close Unused Duplicates", #selector(toggleFinderCloser))
        toggle.state = settings.closeDuplicateFinderWindows ? .on : .off
        menu.addItem(toggle)

        menu.addItem(.separator())
        menu.addItem(withTitle: "Close After Unused For", action: nil, keyEquivalent: "").isEnabled = false
        for seconds in finderPresets {
            let it = item(Self.describe(seconds), #selector(chooseFinderTimeout(_:)))
            it.representedObject = seconds
            it.indentationLevel = 1
            it.state = seconds == settings.duplicateFinderWindowTimeout ? .on : .off
            menu.addItem(it)
        }

        menu.addItem(.separator())
        menu.addItem(item("Close Duplicates Now", #selector(closeFinderDuplicatesNow)))

        if finderCloser.access == .denied {
            menu.addItem(.separator())
            menu.addItem(withTitle: "Spirited Away isn't allowed to control Finder.",
                         action: nil, keyEquivalent: "").isEnabled = false
            menu.addItem(item("Open Automation Settings…", #selector(openAutomationSettings)))
        }
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        return it
    }

    // MARK: - Actions

    @objc private func toggleEnabled() {
        settings.enabled.toggle()
        if settings.enabled { hider.resetCountdowns() }
        updateIcon()
    }

    @objc private func chooseTimeout(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        settings.timeout = seconds
    }

    @objc private func chooseCustomTimeout() {
        let alert = NSAlert()
        alert.messageText = "Hide apps after how many minutes?"
        alert.informativeText = "Apps left in the background longer than this are hidden."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.stringValue = String(format: "%g", settings.timeout / 60)
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = field.stringValue.replacingOccurrences(of: ",", with: ".")
        if let minutes = Double(text.trimmingCharacters(in: .whitespaces)), minutes > 0 {
            settings.timeout = minutes * 60
        } else {
            NSSound.beep()
        }
    }

    @objc private func toggleExclusion(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.setExcluded(id, sender.state != .on)
    }

    @objc private func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.title = "Choose applications that should never be hidden"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier {
                settings.setExcluded(id, true)
            }
        }
    }

    @objc private func toggleFinderCloser() {
        settings.closeDuplicateFinderWindows.toggle()
        if settings.closeDuplicateFinderWindows { finderCloser.requestAccess() }
    }

    @objc private func chooseFinderTimeout(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        settings.duplicateFinderWindowTimeout = seconds
    }

    @objc private func closeFinderDuplicatesNow() {
        if finderCloser.access == .granted {
            finderCloser.closeDuplicatesNow()
        } else {
            finderCloser.requestAccess()
        }
    }

    @objc private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func hideNow() {
        hider.hideAllInactiveNow()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.informativeText = "Could not change the login item: \(error.localizedDescription)\n\nMake sure Spirited Away is in your Applications folder."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Hides applications you haven't used for a while."),
        ])
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Formatting

    static func describe(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : (seconds >= 60 ? [.minute, .second] : [.second])
        return formatter.string(from: seconds) ?? "\(Int(seconds)) seconds"
    }

    static func countdown(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func icon(_ image: NSImage?) -> NSImage? {
        guard let copy = image?.copy() as? NSImage else { return nil }
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }
}
