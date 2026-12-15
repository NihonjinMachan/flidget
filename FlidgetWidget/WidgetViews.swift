import SwiftUI
import WidgetKit

struct FlightWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlightEntry

    var body: some View {
        Group {
            if let lookup = entry.lookup, let number = entry.flightNumber, let current = lookup.current {
                FlightInfoView(
                    displayNumber: lookup.airline?.flight ?? number,
                    airline: lookup.airline?.name,
                    current: current,
                    now: entry.date,
                    family: family
                )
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

// MARK: - Main content

struct FlightInfoView: View {
    let displayNumber: String
    let airline: String?
    let current: CurrentFlight
    let now: Date
    let family: WidgetFamily

    private var fraction: Double { current.fraction(at: now) }
    private var percent: Int { Int((fraction * 100).rounded()) }

    var body: some View {
        if family == .systemSmall {
            smallLayout
        } else {
            mediumLayout
        }
    }

    // MARK: Small

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 4) {
                Text(displayNumber)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Spacer(minLength: 2)
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
            }

            Text(airline ?? statusText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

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
                    .foregroundStyle(Color.flightGreen)
                Text(remainingText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        case .landed:
            Text("Landed")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.flightGreen)
        case .scheduled:
            if let departure = current.departureTime {
                Text("Departs \(FlightFormat.time(departure, timeZone: originTimeZone))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("Scheduled")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        case .unknown:
            Text("No live data")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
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
                StatusBadge(text: statusText, color: statusColor)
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

    private var statusText: String {
        switch current.phase {
        case .inFlight:
            return "In flight"
        case .landed:
            return "Landed"
        case .scheduled:
            return "Scheduled"
        case .unknown:
            return "No data"
        }
    }

    private var statusColor: Color {
        switch current.phase {
        case .inFlight:
            return .flightGreen
        case .landed:
            return .flightGreen
        case .scheduled:
            return .orange
        case .unknown:
            return .secondary
        }
    }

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
        switch current.phase {
        case .inFlight:
            return remainingText.isEmpty ? "complete" : remainingText
        case .landed:
            return "arrived"
        case .scheduled:
            return "not departed"
        case .unknown:
            return "no live data"
        }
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

struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.14), in: Capsule())
    }
}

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
                .foregroundStyle(.tint)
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
