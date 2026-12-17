import CoreGraphics
import Foundation

/// Finds which app is on top on each display, whether or not it is active.
enum TopApps {
    /// Windows smaller than this (in either dimension) are ignored: some apps
    /// keep tiny helper windows around that nobody sees.
    private static let minimumSize: CGFloat = 50

    /// For each display, the pid in `pids` owning the topmost normal window.
    /// A window belongs to the display that shows most of it, so one that only
    /// pokes into a neighboring display doesn't count there.
    /// Returns nil if the window server can't tell, e.g. while displays sleep.
    ///
    /// Needs no Screen Recording permission, since window titles aren't used.
    static func current(among pids: Set<pid_t>) -> Set<pid_t>? {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]],
              !windows.isEmpty else { return nil }

        let displays = displayBounds()
        var uncovered = Set(displays.keys)
        var top = Set<pid_t>()
        for window in windows {  // front to back
            if uncovered.isEmpty { break }
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  window[kCGWindowLayer as String] as? Int == 0,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let boundsInfo = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo),
                  bounds.width >= minimumSize, bounds.height >= minimumSize,
                  let display = mainDisplay(of: bounds, among: displays) else { continue }
            if uncovered.remove(display) != nil { top.insert(pid) }
        }
        return top
    }

    private static func displayBounds() -> [CGDirectDisplayID: CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success else { return [:] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [:] }
        return Dictionary(uniqueKeysWithValues: ids.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) })
    }

    /// The display showing the largest part of `rect`, if any shows it.
    private static func mainDisplay(of rect: CGRect, among displays: [CGDirectDisplayID: CGRect]) -> CGDirectDisplayID? {
        func area(_ display: CGRect) -> CGFloat {
            let shared = display.intersection(rect)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return displays.map { (id: $0.key, area: area($0.value)) }
            .filter { $0.area > 0 }
            .max { $0.area < $1.area }?.id
    }
}
