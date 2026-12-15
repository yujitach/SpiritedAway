import AppKit

/// The "Never Hide" submenu: one row per app, with its icon, its name on the
/// left and, right-aligned, when it will be hidden. Hidden apps are dimmed
/// but stay clickable, so they can still be excluded. While the submenu is
/// open, the countdowns tick.
@MainActor
final class NeverHideMenu: NSObject, NSMenuDelegate {
    private let settings = Settings.shared
    private let hider: AppHider

    private let nameFont = NSFont.menuFont(ofSize: 0)
    private lazy var statusFont = NSFont.monospacedDigitSystemFont(ofSize: nameFont.pointSize, weight: .regular)
    private let iconSize: CGFloat = 16

    /// Rows for running apps, refreshed while the menu is open.
    private var rows: [(item: NSMenuItem, app: NSRunningApplication, name: String, icon: NSImage?)] = []
    /// Where the right edge of the status column goes, from the title's start.
    private var tabLocation: CGFloat = 0
    private var timer: Timer?

    init(hider: AppHider) {
        self.hider = hider
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        rows = []

        let excluded = settings.excludedBundleIDs
        let running = hider.candidateApps
            .filter { $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }

        var seen = Set<String>()
        for app in running {
            guard let id = app.bundleIdentifier, seen.insert(id).inserted else { continue }
            let it = row(id: id, excluded: excluded.contains(id))
            rows.append((it, app, app.localizedName ?? id, Self.icon(app.icon)))
            menu.addItem(it)
        }

        // Excluded apps that aren't running right now.
        var others: [(item: NSMenuItem, name: String, icon: NSImage?)] = []
        for id in excluded.subtracting(seen).sorted() {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let name = url.map { FileManager.default.displayName(atPath: $0.path) }?
                .replacingOccurrences(of: ".app", with: "") ?? id
            let icon = url.map { Self.icon(NSWorkspace.shared.icon(forFile: $0.path)) } ?? nil
            others.append((row(id: id, excluded: true), name, icon))
        }

        // Status column: wide enough for the longest name plus a gap plus the
        // longest countdown we could show.
        let longestName = (rows.map(\.name) + others.map(\.name))
            .map { ($0 as NSString).size(withAttributes: [.font: nameFont]).width }
            .max() ?? 0
        let zeros = String(AppDelegate.countdown(settings.timeout).map { $0.isNumber ? "0" : $0 })
        let sampleStatus = String(localized: "hides in \(zeros)")
        let statusWidth = (sampleStatus as NSString).size(withAttributes: [.font: statusFont]).width
        let iconWidth = iconSize + (" " as NSString).size(withAttributes: [.font: nameFont]).width
        tabLocation = ceil(iconWidth + longestName + 28 + statusWidth)

        refresh()

        if !others.isEmpty {
            menu.addItem(.separator())
            for other in others {
                other.item.attributedTitle = title(name: other.name, icon: other.icon, status: nil, dimmed: false)
                menu.addItem(other.item)
            }
        }

        menu.addItem(.separator())
        let add = NSMenuItem(title: String(localized: "Add Application…"), action: #selector(addExcludedApp), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        return menu
    }

    private func row(id: String, excluded: Bool) -> NSMenuItem {
        let it = NSMenuItem(title: "", action: #selector(toggleExclusion(_:)), keyEquivalent: "")
        it.target = self
        it.representedObject = id
        it.state = excluded ? .on : .off
        return it
    }

    private func refresh() {
        let now = Date()
        for row in rows {
            let status = hider.secondsUntilHidden(row.app, now: now).map { String(localized: "hides in \(AppDelegate.countdown($0))") }
            row.item.attributedTitle = title(name: row.name, icon: row.icon, status: status,
                                             dimmed: row.app.isHidden)
        }
    }

    private func title(name: String, icon: NSImage?, status: String?, dimmed: Bool) -> NSAttributedString {
        let s = NSMutableAttributedString()

        // The icon goes into the title itself, so it always shows.
        if let icon {
            let attachment = NSTextAttachment()
            attachment.image = dimmed ? Self.faded(icon) : icon
            attachment.bounds = CGRect(x: 0, y: (nameFont.capHeight - iconSize) / 2,
                                       width: iconSize, height: iconSize)
            s.append(NSAttributedString(attachment: attachment))
            s.append(NSAttributedString(string: " ", attributes: [.font: nameFont]))
        }

        var nameAttributes: [NSAttributedString.Key: Any] = [.font: nameFont]
        if dimmed { nameAttributes[.foregroundColor] = NSColor.tertiaryLabelColor }
        s.append(NSAttributedString(string: name, attributes: nameAttributes))

        if let status {
            s.append(NSAttributedString(string: "\t" + status, attributes: [
                .font: statusFont,
                .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: tabLocation)]
        s.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: s.length))
        return s
    }

    // MARK: - Live countdown

    func menuWillOpen(_ menu: NSMenu) {
        timer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)  // .common includes menu tracking
        self.timer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Actions

    @objc private func toggleExclusion(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.setExcluded(id, sender.state != .on)
    }

    @objc private func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose applications that should never be hidden")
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

    // MARK: - Icons

    static func icon(_ image: NSImage?) -> NSImage? {
        guard let copy = image?.copy() as? NSImage else { return nil }
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    static func faded(_ image: NSImage) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.35)
            return true
        }
    }
}
