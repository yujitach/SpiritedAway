import Foundation

/// User preferences, persisted in UserDefaults.
@MainActor
final class Settings {
    static let shared = Settings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let enabled = "enabled"
        static let timeout = "timeout"
        static let hideFrontmost = "hideEvenWhenFrontmost"
        static let excluded = "excludedBundleIDs"
        static let finderEnabled = "closeDuplicateFinderWindows"
        static let finderTimeout = "duplicateFinderWindowTimeout"
    }

    private init() {
        defaults.register(defaults: [
            Key.enabled: true,
            Key.timeout: 600.0,
            Key.hideFrontmost: false,
            Key.excluded: [String](),
            Key.finderEnabled: true,
            Key.finderTimeout: 3600.0,
        ])
    }

    /// Whether duplicate Finder windows (same folder) get closed.
    var closeDuplicateFinderWindows: Bool {
        get { defaults.bool(forKey: Key.finderEnabled) }
        set { defaults.set(newValue, forKey: Key.finderEnabled) }
    }

    /// Seconds a duplicate Finder window may stay unused before it is closed.
    var duplicateFinderWindowTimeout: TimeInterval {
        get { max(10, defaults.double(forKey: Key.finderTimeout)) }
        set { defaults.set(max(10, newValue), forKey: Key.finderTimeout) }
    }

    /// Whether automatic hiding is turned on.
    var enabled: Bool {
        get { defaults.bool(forKey: Key.enabled) }
        set { defaults.set(newValue, forKey: Key.enabled) }
    }

    /// Seconds an app may stay in the background before it is hidden.
    var timeout: TimeInterval {
        get { max(5, defaults.double(forKey: Key.timeout)) }
        set { defaults.set(max(5, newValue), forKey: Key.timeout) }
    }

    /// Whether inactive apps get hidden even when on top on some display.
    var hideEvenWhenFrontmost: Bool {
        get { defaults.bool(forKey: Key.hideFrontmost) }
        set { defaults.set(newValue, forKey: Key.hideFrontmost) }
    }

    /// Bundle identifiers of apps that are never hidden.
    var excludedBundleIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.excluded) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.excluded) }
    }

    func isExcluded(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return excludedBundleIDs.contains(bundleID)
    }

    func setExcluded(_ bundleID: String, _ excluded: Bool) {
        var set = excludedBundleIDs
        if excluded { set.insert(bundleID) } else { set.remove(bundleID) }
        excludedBundleIDs = set
    }
}
