import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let hider = AppHider()
    private let finderCloser = FinderWindowCloser()
    private lazy var neverHide = NeverHideMenu(hider: hider)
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
        statusItem.button?.toolTip = settings.enabled ? "Spirited Away" : String(localized: "Spirited Away (paused)")
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status = settings.enabled
            ? String(localized: "Hiding apps idle for \(Self.describe(settings.timeout))")
            : String(localized: "Paused")
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "").isEnabled = false

        let toggle = item(settings.enabled ? String(localized: "Pause") : String(localized: "Resume"), #selector(toggleEnabled))
        menu.addItem(toggle)
        menu.addItem(.separator())

        // Hide After ▸
        let timeoutItem = NSMenuItem(title: String(localized: "Hide After"), action: nil, keyEquivalent: "")
        let timeoutMenu = NSMenu()
        var matchedPreset = false
        for seconds in presets {
            let it = item(Self.describe(seconds), #selector(chooseTimeout(_:)))
            it.representedObject = seconds
            if seconds == settings.timeout { it.state = .on; matchedPreset = true }
            timeoutMenu.addItem(it)
        }
        timeoutMenu.addItem(.separator())
        let custom = item(matchedPreset ? String(localized: "Custom…")
                                        : String(localized: "Custom (\(Self.describe(settings.timeout)))…"),
                          #selector(chooseCustomTimeout))
        if !matchedPreset { custom.state = .on }
        timeoutMenu.addItem(custom)
        timeoutItem.submenu = timeoutMenu
        menu.addItem(timeoutItem)

        let frontmost = item(String(localized: "Hide Even When Frontmost"), #selector(toggleHideFrontmost))
        frontmost.state = settings.hideEvenWhenFrontmost ? .on : .off
        menu.addItem(frontmost)

        // Never Hide ▸
        let excludeItem = NSMenuItem(title: String(localized: "Never Hide"), action: nil, keyEquivalent: "")
        excludeItem.submenu = neverHide.makeMenu()
        menu.addItem(excludeItem)

        // Duplicate Finder Windows ▸
        let finderItem = NSMenuItem(title: String(localized: "Duplicate Finder Windows"), action: nil, keyEquivalent: "")
        finderItem.submenu = buildFinderMenu()
        menu.addItem(finderItem)

        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Hide Inactive Apps Now"), #selector(hideNow), key: "h"))
        menu.addItem(.separator())

        let login = item(String(localized: "Launch at Login"), #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item(String(localized: "About Spirited Away"), #selector(showAbout)))
        menu.addItem(item(String(localized: "Quit Spirited Away"), #selector(quit), key: "q"))
    }

    private func buildFinderMenu() -> NSMenu {
        let menu = NSMenu()
        let toggle = item(String(localized: "Close Unused Duplicates"), #selector(toggleFinderCloser))
        toggle.state = settings.closeDuplicateFinderWindows ? .on : .off
        menu.addItem(toggle)

        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Close After Unused For"), action: nil, keyEquivalent: "").isEnabled = false
        for seconds in finderPresets {
            let it = item(Self.describe(seconds), #selector(chooseFinderTimeout(_:)))
            it.representedObject = seconds
            it.indentationLevel = 1
            it.state = seconds == settings.duplicateFinderWindowTimeout ? .on : .off
            menu.addItem(it)
        }

        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Close Duplicates Now"), #selector(closeFinderDuplicatesNow)))

        if finderCloser.access == .denied {
            menu.addItem(.separator())
            menu.addItem(withTitle: String(localized: "Spirited Away isn't allowed to control Finder."),
                         action: nil, keyEquivalent: "").isEnabled = false
            menu.addItem(item(String(localized: "Open Automation Settings…"), #selector(openAutomationSettings)))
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
        alert.messageText = String(localized: "Hide apps after how many minutes?")
        alert.informativeText = String(localized: "Apps left in the background longer than this are hidden.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.stringValue = String(format: "%g", settings.timeout / 60)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "OK"))
        alert.addButton(withTitle: String(localized: "Cancel"))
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

    @objc private func toggleHideFrontmost() {
        settings.hideEvenWhenFrontmost.toggle()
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
            alert.informativeText = String(localized: "Could not change the login item: \(error.localizedDescription)\n\nMake sure Spirited Away is in your Applications folder.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: String(localized: "Hides applications you haven't used for a while.")),
        ])
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Formatting

    static func describe(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        // Spell durations in the language the menus are shown in.
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        formatter.calendar = calendar
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : (seconds >= 60 ? [.minute, .second] : [.second])
        return formatter.string(from: seconds) ?? String(localized: "\(Int(seconds)) seconds")
    }

    static func countdown(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}
