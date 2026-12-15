import Foundation

/// Data shared between the app and the widget through an App Group.
enum SharedStore {
    static let appGroupID = "group.com.naqeeb.flidget"

    private static let savedKey = "savedFlightNumbers"
    private static let cacheKey = "cachedFlights"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    // MARK: Saved flight numbers

    static var savedFlights: [String] {
        defaults.stringArray(forKey: savedKey) ?? []
    }

    @discardableResult
    static func addFlight(_ number: String) -> String? {
        guard let clean = FlightAPI.normalize(number) else { return nil }
        var list = savedFlights
        if !list.contains(clean) {
            list.insert(clean, at: 0)
            defaults.set(list, forKey: savedKey)
        }
        return clean
    }

    static func removeFlight(_ number: String) {
        var list = savedFlights
        list.removeAll { $0 == number }
        defaults.set(list, forKey: savedKey)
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
        }
    }

    static func removeCachedFlight(_ number: String) {
        var all = cache
        all.removeValue(forKey: number)
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: cacheKey)
        }
    }
}
