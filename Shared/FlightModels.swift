import Foundation

// MARK: - API response (planedata.io /api/callsign/{flight})

struct Airline: Codable, Hashable {
    let name: String
    let iata: String?
    let flight: String?
}

struct Airport: Codable, Hashable {
    let code: String
    let icao: String?
    let iata: String?
    let name: String?
    let city: String?
    let country: String?
    let lat: Double
    let lon: Double
    let tz: String?

    var timeZone: TimeZone {
        TimeZone(identifier: tz ?? "") ?? .current
    }
}

struct FlightPosition: Codable, Hashable {
    let lat: Double
    let lon: Double
    let altFt: Double?
    let gsKt: Double?
    let track: Double?
    let lastHeard: Double?
    let inCoverage: Bool?
}

struct FlightProgress: Codable, Hashable {
    let elapsedS: Double?
    let takeoffAt: Double?
    let totalKm: Double?
    let remainingKm: Double?
    let eta: Double?
    let etaMethod: String?
    let positionEstimated: Bool?
}

struct Aircraft: Codable, Hashable {
    let icao24: String?
    let reg: String?
    let type: String?
    let typeDescription: String?
    let operatorName: String?

    enum CodingKeys: String, CodingKey {
        case icao24
        case reg
        case type
        case typeDescription = "description"
        case operatorName = "operator"
    }
}

struct CurrentFlight: Codable, Hashable {
    let id: String?
    let icao24: String?
    let callsign: String?
    let status: String?
    let progress: FlightProgress?
    let origin: Airport?
    let destination: Airport?
    let takeoffAt: Double?
    let landingAt: Double?
    let eta: Double?
    let position: FlightPosition?
    let aircraft: Aircraft?
}

struct FlightLookup: Codable, Hashable {
    let callsign: String
    let airline: Airline?
    let current: CurrentFlight?
}

struct CachedFlight: Codable, Hashable {
    let lookup: FlightLookup
    let fetchedAt: Date
}

// MARK: - Derived state

enum FlightPhase {
    case scheduled
    case inFlight
    case landed
    case unknown
}

extension CurrentFlight {
    var phase: FlightPhase {
        if landingAt != nil { return .landed }
        switch status?.lowercased() {
        case "landed", "arrived":
            return .landed
        case "active", "lost":
            // "lost" means the plane left receiver coverage. The server still
            // estimates the position and ETA, so the flight is still in the air.
            return (takeoffAt ?? progress?.takeoffAt) != nil ? .inFlight : .scheduled
        case "scheduled":
            return .scheduled
        case .some:
            return .unknown
        case .none:
            return (takeoffAt ?? progress?.takeoffAt) != nil ? .inFlight : .unknown
        }
    }

    /// True while the position is a guess (out of receiver coverage).
    var isEstimated: Bool {
        progress?.positionEstimated == true || position?.inCoverage == false
    }

    /// Completed share of the route, from 0 to 1.
    func fraction(at now: Date = Date()) -> Double {
        if phase == .landed { return 1 }
        if let progress {
            if let total = progress.totalKm, let remaining = progress.remainingKm, total > 0 {
                return min(max(1 - remaining / total, 0), 1)
            }
            if let takeoff = progress.takeoffAt, let eta = progress.eta, eta > takeoff {
                let value = (now.timeIntervalSince1970 - takeoff) / (eta - takeoff)
                return min(max(value, 0), 1)
            }
        }
        return 0
    }

    func minutesRemaining(at now: Date = Date()) -> Int? {
        guard phase == .inFlight else { return nil }
        guard let etaTime = progress?.eta ?? eta, etaTime > now.timeIntervalSince1970 else { return nil }
        return max(1, Int((etaTime - now.timeIntervalSince1970) / 60))
    }

    var remainingKm: Double? {
        guard phase == .inFlight else { return nil }
        guard let km = progress?.remainingKm, km > 0 else { return nil }
        return km
    }

    var departureTime: Double? {
        takeoffAt ?? progress?.takeoffAt
    }

    var arrivalTime: Double? {
        landingAt ?? progress?.eta ?? eta
    }
}

// MARK: - Formatting helpers

enum FlightFormat {
    static func time(_ epoch: Double?, timeZone: TimeZone) -> String {
        guard let epoch else { return "—" }
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = timeZone
        return formatter.string(from: Date(timeIntervalSince1970: epoch))
    }

    /// 24-hour clock time in the device's time zone, for example "14:05".
    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
