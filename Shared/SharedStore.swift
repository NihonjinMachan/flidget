import Foundation

/// Data shared between the app and the widget through an App Group.
enum SharedStore {
    static let appGroupID = "group.com.naqeeb.flidget"

    private static let trackedKey = "trackedFlight"
    private static let cacheKey = "cachedFlights"
    private static let pendingKey = "pendingFlight"
    private static let pendingAtKey = "pendingFlightAt"
    private static let loadingSinceKey = "loadingSince"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    // MARK: Latest searched flight

    /// The flight number from the latest search in the app.
    static var trackedFlight: String? {
        defaults.string(forKey: trackedKey)
    }

    @discardableResult
    static func setTrackedFlight(_ number: String) -> String? {
        guard let clean = FlightAPI.normalize(number) else { return nil }
        defaults.set(clean, forKey: trackedKey)
        defaults.synchronize()
        return clean
    }

    static func clearTrackedFlight() {
        defaults.removeObject(forKey: trackedKey)
        defaults.synchronize()
    }

    // MARK: Loading indicator

    /// Set by the app while it fetches data for a newly added flight,
    /// so the widget can show its loading state at once.
    static func isPendingFlight(_ number: String) -> Bool {
        guard defaults.string(forKey: pendingKey) == number,
              let at = defaults.object(forKey: pendingAtKey) as? Date
        else { return false }
        // Expire on its own in case the app stops before it can clear the flag.
        return Date().timeIntervalSince(at) < 15
    }

    static func setPendingFlight(_ number: String?) {
        if let number {
            defaults.set(number, forKey: pendingKey)
            defaults.set(Date(), forKey: pendingAtKey)
        } else {
            defaults.removeObject(forKey: pendingKey)
            defaults.removeObject(forKey: pendingAtKey)
        }
        defaults.synchronize()
    }

    /// When the widget first showed the loading state for a flight with no cached data.
    static var loadingSince: Date? {
        defaults.object(forKey: loadingSinceKey) as? Date
    }

    static func setLoadingSince(_ date: Date?) {
        if let date {
            defaults.set(date, forKey: loadingSinceKey)
        } else {
            defaults.removeObject(forKey: loadingSinceKey)
        }
        defaults.synchronize()
    }

    // MARK: Last known data (fallback when offline)

    private static var cache: [String: CachedFlight] {
        guard let data = defaults.data(forKey: cacheKey),
              let decoded = try? JSONDecoder().decode([String: CachedFlight].self, from: data)
        else { return [:] }
        return decoded
    }

    static func cachedFlight(_ number: String) -> CachedFlight? {
        cache[number]
    }

    static func saveCachedFlight(_ cached: CachedFlight, for number: String) {
        var all = cache
        all[number] = cached
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: cacheKey)
            defaults.synchronize()
        }
    }

    static func removeCachedFlight(_ number: String) {
        var all = cache
        all.removeValue(forKey: number)
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: cacheKey)
            defaults.synchronize()
        }
    }

    static func clearCache() {
        defaults.removeObject(forKey: cacheKey)
        defaults.synchronize()
    }
}
