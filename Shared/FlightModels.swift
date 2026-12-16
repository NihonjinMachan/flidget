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

/// Normal schedule for a flight, from the API's "usual" list.
struct UsualSchedule: Codable, Hashable {
    let origin: String
    let dest: String
    let n: Int?
    let last: Double?
    let departsUtcMin: Int?
    let durationS: Double?
    /// Days of the week, 0 = Sunday.
    let days: [Int]?
}

struct FlightLookup: Codable, Hashable {
    let callsign: String
    let airline: Airline?
    let current: CurrentFlight?
    var usual: [UsualSchedule]? = nil
    /// Past flights. The widget uses the newest one to fill in airports and a recent landing.
    var past: [CurrentFlight]? = nil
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

// MARK: - Inferred state (scheduled / landed)

extension FlightLookup {
    /// The live flight from the API, or a flight inferred from the schedule and past flights.
    /// The API returns `current: null` between flights, so the app makes its own
    /// scheduled and recently landed state.
    func resolvedCurrent(at now: Date = Date()) -> CurrentFlight? {
        if let current { return current }

        let nowTs = now.timeIntervalSince1970

        // Landed: the latest past flight landed in the last 6 hours.
        if let lastPast = (past ?? []).compactMap({ flight -> (CurrentFlight, Double)? in
            guard let landedAt = flight.arrivalTime else { return nil }
            return (flight, landedAt)
        }).max(by: { $0.1 < $1.1 })?.0,
           let landedAt = lastPast.arrivalTime,
           nowTs >= landedAt,
           nowTs - landedAt < 6 * 3600 {
            return CurrentFlight(
                id: lastPast.id, icao24: lastPast.icao24, callsign: lastPast.callsign ?? callsign,
                status: "landed", progress: lastPast.progress, origin: lastPast.origin,
                destination: lastPast.destination, takeoffAt: lastPast.takeoffAt,
                landingAt: landedAt, eta: lastPast.eta, position: nil, aircraft: lastPast.aircraft
            )
        }

        // Scheduled: the next departure from the usual schedule is in the future.
        guard let schedule = usual?.first(where: { $0.departsUtcMin != nil }),
              let next = nextDeparture(for: schedule, after: now),
              next > nowTs
        else { return nil }

        let pastMatch = (past ?? []).first {
            $0.origin?.icao == schedule.origin && $0.destination?.icao == schedule.dest
        } ?? past?.first
        let origin = pastMatch?.origin ?? inferredAirport(schedule.origin)
        let destination = pastMatch?.destination ?? inferredAirport(schedule.dest)

        let progress = FlightProgress(
            elapsedS: nil, takeoffAt: next, totalKm: nil, remainingKm: nil,
            eta: next + (schedule.durationS ?? 0), etaMethod: nil, positionEstimated: nil
        )
        return CurrentFlight(
            id: nil, icao24: nil, callsign: callsign, status: "scheduled", progress: progress,
            origin: origin, destination: destination, takeoffAt: nil, landingAt: nil,
            eta: nil, position: nil, aircraft: nil
        )
    }

    private func nextDeparture(for schedule: UsualSchedule, after now: Date) -> Double? {
        guard let departsMin = schedule.departsUtcMin else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let days = Set(schedule.days ?? [])
        let allowedDays = days.isEmpty ? Set(0...6) : days

        let today = calendar.startOfDay(for: now)
        for offset in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            // Calendar weekday is 1 = Sunday; the API uses 0 = Sunday.
            let weekday = calendar.component(.weekday, from: day) - 1
            guard allowedDays.contains(weekday) else { continue }
            guard let departure = calendar.date(byAdding: .minute, value: departsMin, to: day) else { continue }
            if departure.timeIntervalSince(now) > 0 {
                return departure.timeIntervalSince1970
            }
        }
        return nil
    }

    private func inferredAirport(_ icao: String) -> Airport {
        Airport(code: icao, icao: icao, iata: nil, name: nil, city: nil, country: nil, lat: 0, lon: 0, tz: nil)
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

    /// Short weekday and date in the given time zone, for example "Mon, Dec 21".
    static func dayDate(_ epoch: Double, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d"
        formatter.timeZone = timeZone
        return formatter.string(from: Date(timeIntervalSince1970: epoch))
    }

    /// True when the epoch falls on the same calendar day as `date` in the given time zone.
    static func isSameDay(_ epoch: Double, as date: Date, timeZone: TimeZone) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.isDate(Date(timeIntervalSince1970: epoch), inSameDayAs: date)
    }

    /// 24-hour clock time in the device's time zone, for example "14:05".
    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
