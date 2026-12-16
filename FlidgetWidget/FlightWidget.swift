import WidgetKit
import SwiftUI

struct FlightEntry: TimelineEntry {
    let date: Date
    let flightNumber: String?
    let lookup: FlightLookup?
    let fetchedAt: Date?
    /// True while the app fetches data for a newly added flight.
    var loading: Bool = false
}

struct FlightTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FlightEntry {
        FlightEntry(
            date: Date(),
            flightNumber: "AS673",
            lookup: .placeholder,
            fetchedAt: Date()
        )
    }

    func snapshot(for configuration: SelectFlightIntent, in context: Context) async -> FlightEntry {
        if context.isPreview {
            return placeholder(in: context)
        }
        return await makeEntry(for: configuration, at: Date())
    }

    func timeline(for configuration: SelectFlightIntent, in context: Context) async -> Timeline<FlightEntry> {
        let now = Date()
        let entry = await makeEntry(for: configuration, at: now)

        // Ask for a new entry sooner while a flight is in the air.
        let minutes: Int
        switch entry.lookup?.resolvedCurrent(at: now)?.phase {
        case .inFlight:
            minutes = 15
        case .landed:
            minutes = 120
        default:
            minutes = 30
        }

        // If the app is still fetching, try again after a few seconds in case it stops.
        let next = now.addingTimeInterval(entry.loading ? 5 : TimeInterval(minutes * 60))
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func makeEntry(for configuration: SelectFlightIntent, at date: Date) async -> FlightEntry {
        let saved = SharedStore.savedFlights
        // The widget can keep a flight that was picked before it was deleted.
        // If that flight is no longer saved, use the newest saved flight instead.
        let configured = configuration.flight?.number
        let number: String?
        if saved.isEmpty {
            number = nil
        } else if let configured, saved.contains(configured) {
            number = configured
        } else {
            number = saved.first
        }

        guard let number else {
            return FlightEntry(date: date, flightNumber: nil, lookup: nil, fetchedAt: nil)
        }

        // The app just added this flight and is fetching its data now.
        if SharedStore.isPendingFlight(number) {
            return FlightEntry(date: date, flightNumber: number, lookup: nil, fetchedAt: nil, loading: true)
        }

        // No cached data yet: show the loading state first and fetch on the next refresh,
        // so the old widget content does not stay on screen during the slow request.
        if SharedStore.cachedFlight(number) == nil {
            let waited = SharedStore.loadingSince.map { date.timeIntervalSince($0) } ?? -1
            if waited < 1.5 {
                SharedStore.setLoadingSince(date)
                return FlightEntry(date: date, flightNumber: number, lookup: nil, fetchedAt: nil, loading: true)
            }
            SharedStore.setLoadingSince(nil)
        }

        // The app fetched the data a moment ago: use it without another slow request.
        if let cached = SharedStore.cachedFlight(number), date.timeIntervalSince(cached.fetchedAt) < 120 {
            return FlightEntry(date: date, flightNumber: number, lookup: cached.lookup, fetchedAt: cached.fetchedAt)
        }

        do {
            let lookup = try await FlightAPI.shared.fetch(flightNumber: number)
            SharedStore.saveCachedFlight(CachedFlight(lookup: lookup, fetchedAt: date), for: number)
            return FlightEntry(date: date, flightNumber: number, lookup: lookup, fetchedAt: date)
        } catch {
            // Keep showing the last known data when the API is down.
            if let cached = SharedStore.cachedFlight(number) {
                return FlightEntry(date: date, flightNumber: number, lookup: cached.lookup, fetchedAt: cached.fetchedAt)
            }
            // No data at all (invalid flight number, API down with no cache): show the unavailable state.
            return FlightEntry(date: date, flightNumber: number, lookup: nil, fetchedAt: nil)
        }
    }
}

struct FlightWidget: Widget {
    let kind = "FlightWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectFlightIntent.self, provider: FlightTimelineProvider()) { entry in
            FlightWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Flidget")
        .description("See your flight's progress at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

extension FlightLookup {
    /// Sample data for the widget gallery and previews.
    static var placeholder: FlightLookup {
        FlightLookup(callsign: "ASA673", airline: Airline(name: "Alaska Airlines", iata: "AS", flight: "AS673"), current: placeholderCurrent)
    }

    static var placeholderCurrent: CurrentFlight {
        let now = Date().timeIntervalSince1970
        let origin = Airport(
            code: "SEA", icao: "KSEA", iata: "SEA",
            name: "Seattle–Tacoma International Airport", city: "Seattle", country: "US",
            lat: 47.45, lon: -122.31, tz: "America/Los_Angeles"
        )
        let destination = Airport(
            code: "FAI", icao: "PAFA", iata: "FAI",
            name: "Fairbanks International Airport", city: "Fairbanks", country: "US",
            lat: 64.81, lon: -147.86, tz: "America/Anchorage"
        )
        let progress = FlightProgress(
            elapsedS: 7800, takeoffAt: now - 7800, totalKm: 2462, remainingKm: 620,
            eta: now + 5000, etaMethod: "blend", positionEstimated: false
        )
        let position = FlightPosition(lat: 59.5, lon: -135.0, altFt: 37000, gsKt: 450, track: 310, lastHeard: now, inCoverage: true)
        let aircraft = Aircraft(icao24: "ad8766", reg: "N971AK", type: "B39M", typeDescription: "Boeing 737 MAX 9", operatorName: "Alaska Airlines")
        return CurrentFlight(
            id: "preview", icao24: "ad8766", callsign: "ASA673", status: "active",
            progress: progress, origin: origin, destination: destination,
            takeoffAt: progress.takeoffAt, landingAt: nil, eta: progress.eta,
            position: position, aircraft: aircraft
        )
    }
}
