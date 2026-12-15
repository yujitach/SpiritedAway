import Foundation
import os

let finderLog = Logger(subsystem: "local.SpiritedAway", category: "Finder")

/// A Finder window that shows a real folder.
struct FinderWindow: Sendable {
    let id: Int
    let path: String
    let url: String  // as Finder reports it, used to re-check before closing
    let index: Int  // 0 = frontmost Finder window
}

/// Runs all AppleScript talking to Finder on one dedicated background thread.
///
/// Sending Apple events from the main thread is a bad idea twice over: the UI
/// freezes while Finder answers, and AppKit keeps delivering notifications
/// while it waits, which can start another query inside the first one.
final class FinderScripting: @unchecked Sendable {
    /// Result of talking to Finder: a value, or an AppleScript error number.
    enum Outcome<T: Sendable>: Sendable {
        case success(T)
        case failure(Int)
    }

    private let condition = NSCondition()
    private var jobs: [() -> Void] = []  // guarded by `condition`

    // Only touched on the worker thread.
    private var listScript: NSAppleScript?

    init() {
        let thread = Thread { [unowned self] in self.workerLoop() }
        thread.name = "Spirited Away Finder scripting"
        thread.qualityOfService = .utility
        thread.start()
    }

    /// Lists Finder windows that show a folder, front to back.
    func listWindows(completion: @escaping @Sendable (Outcome<[FinderWindow]>) -> Void) {
        enqueue { completion(self.runList()) }
    }

    /// Closes the Finder window `id`, provided it still shows the folder at `url`.
    func close(windowID id: Int, ifShowing url: String,
               completion: @escaping @Sendable (Outcome<Void>) -> Void) {
        enqueue { completion(self.runClose(id: id, url: url)) }
    }

    // MARK: - Worker thread

    private func enqueue(_ job: @escaping () -> Void) {
        condition.lock()
        jobs.append(job)
        condition.signal()
        condition.unlock()
    }

    private func workerLoop() {
        while true {
            condition.lock()
            while jobs.isEmpty { condition.wait() }
            let job = jobs.removeFirst()
            condition.unlock()
            autoreleasepool { job() }
        }
    }

    /// Output: one "id<TAB>file URL" line per window that shows a folder.
    /// Windows showing Recents, AirDrop, search results etc. are skipped.
    /// Ids and targets are fetched in bulk (a few Apple events in total, not
    /// several per window); if the window list changed meanwhile, the
    /// result is "CHANGED" and the caller just tries again later.
    private static let listSource = """
        tell application id "com.apple.finder"
            with timeout of 20 seconds
                set ids to id of every Finder window
                try
                    set ts to target of every Finder window
                on error
                    set ts to {}
                    repeat with i in ids
                        try
                            set end of ts to target of Finder window id i
                        on error
                            set end of ts to missing value
                        end try
                    end repeat
                end try
                if (count of ts) is not (count of ids) then return "CHANGED"
                set out to ""
                repeat with i from 1 to count of ids
                    try
                        set u to URL of (item i of ts)
                        set out to out & ((item i of ids) as text) & tab & u & linefeed
                    on error e number n
                        set out to out & "ERR" & tab & (n as text) & " " & e & linefeed
                    end try
                end repeat
                if (id of every Finder window) is not ids then return "CHANGED"
                return out
            end timeout
        end tell
        """

    private func runList() -> Outcome<[FinderWindow]> {
        if listScript == nil {
            listScript = NSAppleScript(source: Self.listSource)
            listScript?.compileAndReturnError(nil)
        }
        var error: NSDictionary?
        guard let result = listScript?.executeAndReturnError(&error) else {
            return .failure(Self.errorNumber(error))
        }
        let text = result.stringValue ?? ""
        if text == "CHANGED" { return .failure(0) }
        var windows: [FinderWindow] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            guard let id = Int(parts[0]) else {
                // Not a folder (Recents, AirDrop, a search…): expected, but log it.
                finderLog.debug("Skipped a Finder window: \(parts[1], privacy: .public)")
                continue
            }
            let urlString = String(parts[1])
            guard let url = URL(string: urlString), url.isFileURL else { continue }
            windows.append(FinderWindow(id: id, path: url.standardizedFileURL.path(percentEncoded: false),
                                        url: urlString, index: windows.count))
        }
        return .success(windows)
    }

    private func runClose(id: Int, url: String) -> Outcome<Void> {
        let quoted = url
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
            tell application id "com.apple.finder"
                with timeout of 10 seconds
                    try
                        set w to Finder window id \(id)
                        if URL of (target of w) is "\(quoted)" then close w
                    end try
                end timeout
            end tell
            """
        var error: NSDictionary?
        if NSAppleScript(source: source)?.executeAndReturnError(&error) == nil {
            return .failure(Self.errorNumber(error))
        }
        return .success(())
    }

    private static func errorNumber(_ error: NSDictionary?) -> Int {
        (error?[NSAppleScript.errorNumber] as? Int) ?? -1
    }
}
