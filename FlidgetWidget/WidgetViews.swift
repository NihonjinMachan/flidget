import SwiftUI
import WidgetKit

struct FlightWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlightEntry

    var body: some View {
        Group {
            if let lookup = entry.lookup, let number = entry.flightNumber, let current = lookup.resolvedCurrent(at: entry.date) {
                FlightInfoView(
                    displayNumber: lookup.airline?.flight ?? number,
                    airline: lookup.airline?.name,
                    current: current,
                    now: entry.date,
                    updatedAt: entry.fetchedAt,
                    family: family
                )
            } else if entry.loading {
                // App is fetching data for a new flight: show the same loading look
                // the widget uses on first load.
                FlightInfoView(
                    displayNumber: entry.flightNumber ?? "AS673",
                    airline: placeholderLookup.airline?.name,
                    current: FlightLookup.placeholderCurrent,
                    now: entry.date,
                    updatedAt: entry.fetchedAt,
                    family: family
                )
                .redacted(reason: .placeholder)
            } else if entry.flightNumber != nil {
                // Tracked flight exists but has no live flight, or the API failed with no cache.
                UnavailableView()
            } else {
                // No flight saved yet.
                MessageView(title: "Flidget", message: "Open the app and save a flight number to start.")
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(.systemBackground), Color(.secondarySystemBackground)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

private let placeholderLookup: FlightLookup = .placeholder

// MARK: - Main content

struct FlightInfoView: View {
    let displayNumber: String
    let airline: String?
    let current: CurrentFlight
    let now: Date
    let updatedAt: Date?
    let family: WidgetFamily

    private var fraction: Double { current.fraction(at: now) }
    private var percent: Int { Int((fraction * 100).rounded()) }

    var body: some View {
        switch current.phase {
        case .scheduled, .landed:
            StatusTextView(
                displayNumber: displayNumber,
                airline: airline,
                current: current,
                now: now,
                updatedAt: updatedAt,
                family: family
            )
        default:
            if family == .systemSmall {
                smallLayout
            } else {
                mediumLayout
            }
        }
    }

    // MARK: Small

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(displayNumber)
                .font(.system(size: 17, weight: .bold, design: .rounded))

            if let airline {
                Text(airline)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            RouteBlock(current: current, fraction: fraction, compact: true, routeHeight: 36)

            Spacer(minLength: 4)

            smallFooter
        }
    }

    @ViewBuilder
    private var smallFooter: some View {
        switch current.phase {
        case .inFlight:
            HStack(spacing: 4) {
                Text("\(percent)%")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text(remainingText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        case .landed:
            if let arrival = current.arrivalTime {
                Text("Arrives \(FlightFormat.time(arrival, timeZone: destinationTimeZone))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        case .scheduled:
            if let departure = current.departureTime {
                Text("Departs \(FlightFormat.time(departure, timeZone: originTimeZone))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        case .unknown:
            EmptyView()
        }
    }

    // MARK: Medium

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                Text(displayNumber)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                if let airline {
                    Text(airline)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let updatedAt {
                    Text("Updated \(FlightFormat.clock(updatedAt))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            RouteBlock(current: current, fraction: fraction, compact: false, routeHeight: 42)

            HStack(alignment: .top) {
                timeColumn(title: "Departs", epoch: current.departureTime, tz: originTimeZone, alignment: .leading)

                Spacer(minLength: 6)

                VStack(spacing: 1) {
                    Text("\(percent)%")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(fraction > 0 ? Color.flightGreen : Color.secondary)
                    Text(centerCaption)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                timeColumn(title: "Arrives", epoch: current.arrivalTime, tz: destinationTimeZone, alignment: .trailing)
            }
        }
    }

    private func timeColumn(title: String, epoch: Double?, tz: TimeZone, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(FlightFormat.time(epoch, timeZone: tz))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
        }
    }

    // MARK: Text helpers

    private var originTimeZone: TimeZone {
        current.origin?.timeZone ?? .current
    }

    private var destinationTimeZone: TimeZone {
        current.destination?.timeZone ?? .current
    }

    private var remainingText: String {
        guard let minutes = current.minutesRemaining(at: now) else { return "" }
        if minutes >= 60 {
            return "\(minutes / 60)h \(minutes % 60)m left"
        }
        return "\(minutes)m left"
    }

    private var centerCaption: String {
        current.phase == .inFlight ? remainingText : ""
    }
}

// MARK: - Status text (scheduled / landed)

/// Text-only layout for a flight that has not taken off yet or has already landed.
struct StatusTextView: View {
    let displayNumber: String
    let airline: String?
    let current: CurrentFlight
    let now: Date
    let updatedAt: Date?
    let family: WidgetFamily

    private var isScheduled: Bool { current.phase == .scheduled }

    private var iconTint: Color { isScheduled ? .flightAmber : .flightGreen }

    private var routeText: String {
        if family == .systemSmall {
            return "\(current.origin?.code ?? "—") → \(current.destination?.code ?? "—")"
        }
        return "\(mediumAirport(current.origin)) → \(mediumAirport(current.destination))"
    }

    /// City name and code for the medium view, for example "Edmonton YEG".
    private func mediumAirport(_ airport: Airport?) -> String {
        guard let airport else { return "—" }
        let place = airport.city ?? airport.name
        guard let place, !place.isEmpty else { return airport.code }
        return "\(place) \(airport.code)"
    }

    private var statusMessage: String {
        let originZone = current.origin?.timeZone ?? .current
        let destinationZone = current.destination?.timeZone ?? .current

        if isScheduled {
            guard let departure = current.departureTime else { return "Scheduled to depart" }
            let time = FlightFormat.time(departure, timeZone: originZone)
            if FlightFormat.isSameDay(departure, as: now, timeZone: originZone) {
                return "Scheduled to depart at \(time)"
            }
            let dayDate = FlightFormat.dayDate(departure, timeZone: originZone)
            return "Scheduled to depart on \(dayDate) at \(time)"
        } else {
            guard let arrival = current.arrivalTime else { return "Landed" }
            return "Landed at \(FlightFormat.time(arrival, timeZone: destinationZone))"
        }
    }

    var body: some View {
        if family == .systemSmall {
            smallLayout
        } else {
            mediumLayout
        }
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "airplane")
                .font(.title3)
                .foregroundStyle(iconTint)

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(displayNumber)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                if let airline {
                    Text(airline)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Text(routeText)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(statusMessage)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "airplane")
                    .font(.title3)
                    .foregroundStyle(iconTint)
                Spacer(minLength: 6)
                if let updatedAt {
                    Text("Updated \(FlightFormat.clock(updatedAt))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(displayNumber)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                if let airline {
                    Text(airline)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Text(routeText)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(statusMessage)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Route block (airport codes + arrow line + city names)

struct RouteBlock: View {
    let current: CurrentFlight
    let fraction: Double
    var compact: Bool
    var routeHeight: CGFloat = 42

    var body: some View {
        VStack(spacing: compact ? 0 : 2) {
            HStack {
                Text(current.origin?.code ?? "—")
                Spacer()
                Text(current.destination?.code ?? "—")
            }
            .font(.system(size: compact ? 12 : 13, weight: .bold, design: .rounded))

            RouteProgressView(
                fraction: fraction,
                estimated: current.isEstimated,
                lineWidth: compact ? 3.5 : 4,
                tint: fraction > 0 ? .flightGreen : .secondary
            )
            .frame(height: routeHeight)
            .padding(.horizontal, 2)

            if !compact {
                HStack {
                    Text(current.origin?.city ?? current.origin?.name ?? "")
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(current.destination?.city ?? current.destination?.name ?? "")
                        .lineLimit(1)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Small parts

/// Shown when the flight cannot be tracked: invalid flight number,
/// no live flight, or the API is down and there is no cached data.
struct UnavailableView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "airplane")
                .font(.title3)
                .foregroundStyle(Color.gray.opacity(0.55))
            Spacer(minLength: 0)
            Text("The requested flight cannot be tracked")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MessageView: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "airplane")
                .font(.title3)
                .foregroundStyle(Color.flightTurquoise)
            Spacer(minLength: 0)
            Text(title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
