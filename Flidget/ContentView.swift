import Combine
import SwiftUI
import WidgetKit

struct ContentView: View {
    @State private var flightNumber = ""
    @State private var trackedFlight: String?
    @State private var lookup: FlightLookup?
    @State private var fetchedAt: Date?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var showGuide = false
    @State private var now = Date()
    @State private var didLoad = false
    @FocusState private var fieldFocused: Bool

    private let timer = Timer.publish(every: 15 * 60, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    searchCard

                    if let lookup, let current = lookup.resolvedCurrent(at: now) {
                        liveView(lookup: lookup, current: current)
                    } else if trackedFlight != nil {
                        statusCard
                    } else {
                        emptyView
                    }

                    Button {
                        showGuide = true
                    } label: {
                        Label("Add to Home Screen", systemImage: "rectangle.stack.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Text("Data from planedata.io and The OpenSky Network")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Flidget")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset", systemImage: "arrow.counterclockwise") {
                        reset()
                    }
                    .disabled(trackedFlight == nil && flightNumber.isEmpty)
                }
            }
            .refreshable {
                await refresh(force: true)
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                loadInitial()
            }
            .onReceive(timer) { date in
                now = date
                Task { await refresh(force: false) }
            }
            .sheet(isPresented: $showGuide) {
                GuideView()
            }
        }
    }

    // MARK: - Search

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Flight number, e.g. UA1759", text: $flightNumber)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.search)
                .focused($fieldFocused)
                .onSubmit(search)
                .padding(12)
                .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            Button(action: search) {
                Label("Search", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(flightNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Empty / status

    private var emptyView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "airplane")
                .font(.title)
                .foregroundStyle(Color.flightTurquoise)
            Spacer(minLength: 12)
            Text("Search for a flight")
                .font(.system(size: 18, weight: .bold, design: .rounded))
            Text("Enter a flight number above to see the live route and details.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading flight data…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "airplane")
                        .font(.title3)
                        .foregroundStyle(Color.gray.opacity(0.55))
                    Text("The requested flight cannot be tracked")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text("Pull down to try again.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Live feed

    @ViewBuilder
    private func liveView(lookup: FlightLookup, current: CurrentFlight) -> some View {
        let fraction = current.fraction(at: now)
        let percent = Int((fraction * 100).rounded())

        // Globe card.
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text(lookup.airline?.flight ?? lookup.callsign)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                if let airline = lookup.airline?.name {
                    Text(airline)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let fetchedAt {
                    Text("Updated \(FlightFormat.clock(fetchedAt))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            GlobeView(
                origin: current.origin,
                destination: current.destination,
                fraction: fraction,
                estimated: current.isEstimated
            )
            .frame(height: 280)

            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 6) {
                    Image(systemName: "airplane")
                        .font(.system(size: 13))
                        .foregroundStyle(phaseTint(current.phase))
                    Text(phaseTitle(current.phase))
                        .font(.system(size: 14, weight: .semibold))
                }
                Spacer()
                Text("\(percent)%")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(fraction > 0 ? Color.flightGreen : Color.secondary)
            }

            if let statusText = statusMessage(current: current) {
                Text(statusText)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))

        timesCard(current: current)
        liveDataCard(current: current)
        aircraftCard(current: current)
    }

    private func timesCard(current: CurrentFlight) -> some View {
        let originZone = current.origin?.timeZone ?? .current
        let destZone = current.destination?.timeZone ?? .current

        return InfoCard(title: "Times") {
            HStack(alignment: .top) {
                airportColumn(
                    caption: "DEPARTS",
                    airport: current.origin,
                    epoch: current.departureTime,
                    timeZone: originZone,
                    alignment: .leading
                )
                Spacer(minLength: 8)
                airportColumn(
                    caption: "ARRIVES",
                    airport: current.destination,
                    epoch: current.arrivalTime,
                    timeZone: destZone,
                    alignment: .trailing
                )
            }
        }
    }

    private func liveDataItems(current: CurrentFlight) -> [StatItem] {
        var items: [StatItem] = []

        if current.phase == .inFlight {
            if let minutes = current.minutesRemaining(at: now) {
                items.append(StatItem(label: "Remaining time", value: durationText(minutes: minutes)))
            }
            if let remaining = current.remainingKm {
                items.append(StatItem(label: "Distance left", value: "\(number(remaining)) km"))
            }
        } else if current.phase == .landed,
                  let takeoff = current.departureTime,
                  let landing = current.arrivalTime,
                  landing > takeoff {
            let minutes = Int((landing - takeoff) / 60)
            items.append(StatItem(label: "Flight time", value: durationText(minutes: minutes)))
        }

        if let position = current.position {
            if let alt = position.altFt {
                items.append(StatItem(label: "Altitude", value: "\(number(alt)) ft", detail: "FL\(Int((alt / 100).rounded()))"))
            }
            if let speed = position.gsKt {
                items.append(StatItem(label: "Ground speed", value: "\(number(speed)) kt", detail: "\(number(speed * 1.852)) km/h"))
            }
            if let track = position.track {
                let heading = Int(track.rounded()) % 360
                items.append(StatItem(label: "Heading", value: "\(heading)°", detail: compass(heading)))
            }
        }

        if let total = current.progress?.totalKm, total > 0 {
            items.append(StatItem(label: "Route distance", value: "\(number(total)) km"))
        }

        return items
    }

    @ViewBuilder
    private func liveDataCard(current: CurrentFlight) -> some View {
        let items = liveDataItems(current: current)
        if !items.isEmpty {
            InfoCard(title: "Flight data") {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), alignment: .leading),
                        GridItem(.flexible(), alignment: .leading)
                    ],
                    alignment: .leading,
                    spacing: 12
                ) {
                    ForEach(items) { item in
                        statView(item)
                    }
                }

                if current.isEstimated {
                    Text("Position is estimated. The plane is out of receiver coverage.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func aircraftItems(aircraft: Aircraft) -> [StatItem] {
        var items: [StatItem] = []
        if let reg = aircraft.reg, !reg.isEmpty {
            items.append(StatItem(label: "Registration", value: reg))
        }
        if let type = aircraft.type, !type.isEmpty {
            items.append(StatItem(label: "Aircraft", value: type, detail: aircraft.typeDescription))
        }
        if let operatorName = aircraft.operatorName, !operatorName.isEmpty {
            items.append(StatItem(label: "Operated by", value: operatorName))
        }
        return items
    }

    @ViewBuilder
    private func aircraftCard(current: CurrentFlight) -> some View {
        if let aircraft = current.aircraft {
            let items = aircraftItems(aircraft: aircraft)
            if !items.isEmpty {
                InfoCard(title: "Aircraft") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(items) { item in
                            statView(item)
                        }
                    }
                }
            }
        }
    }

    private func statView(_ item: StatItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(item.value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            if let detail = item.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func airportColumn(
        caption: String,
        airport: Airport?,
        epoch: Double?,
        timeZone: TimeZone,
        alignment: HorizontalAlignment
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(caption)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(airport?.code ?? "—")
                .font(.system(size: 18, weight: .bold, design: .rounded))
            if let place = airport?.city ?? airport?.name, !place.isEmpty {
                Text(place)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(FlightFormat.time(epoch, timeZone: timeZone))
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .padding(.top, 4)
            if let epoch {
                Text(FlightFormat.dayDate(epoch, timeZone: timeZone))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers

    private func phaseTitle(_ phase: FlightPhase) -> String {
        switch phase {
        case .inFlight: return "In flight"
        case .scheduled: return "Scheduled"
        case .landed: return "Landed"
        case .unknown: return "Status unknown"
        }
    }

    private func phaseTint(_ phase: FlightPhase) -> Color {
        switch phase {
        case .inFlight, .landed: return .flightGreen
        case .scheduled: return .flightAmber
        case .unknown: return .secondary
        }
    }

    private func statusMessage(current: CurrentFlight) -> String? {
        let originZone = current.origin?.timeZone ?? .current
        let destinationZone = current.destination?.timeZone ?? .current

        switch current.phase {
        case .inFlight:
            return nil
        case .scheduled:
            guard let departure = current.departureTime else { return "Scheduled to depart" }
            let time = FlightFormat.time(departure, timeZone: originZone)
            if FlightFormat.isSameDay(departure, as: now, timeZone: originZone) {
                return "Scheduled to depart at \(time)"
            }
            let dayDate = FlightFormat.dayDate(departure, timeZone: originZone)
            return "Scheduled to depart on \(dayDate) at \(time)"
        case .landed:
            guard let arrival = current.arrivalTime else { return "Landed" }
            return "Landed at \(FlightFormat.time(arrival, timeZone: destinationZone))"
        case .unknown:
            return nil
        }
    }

    private func durationText(minutes: Int) -> String {
        if minutes >= 60 {
            return "\(minutes / 60)h \(minutes % 60)m"
        }
        return "\(minutes)m"
    }

    private func number(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value.rounded())) ?? String(format: "%.0f", value)
    }

    private func compass(_ degrees: Int) -> String {
        let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((Double(degrees) / 45.0).rounded()) % 8
        return directions[(index + 8) % 8]
    }

    // MARK: - Data loading

    private func loadInitial() {
        if trackedFlight == nil {
            trackedFlight = SharedStore.trackedFlight
        }
        guard let flight = trackedFlight else { return }
        if let cached = SharedStore.cachedFlight(flight) {
            lookup = cached.lookup
            fetchedAt = cached.fetchedAt
        }
        now = Date()
        Task {
            await refresh(force: false, showSpinner: lookup == nil)
        }
    }

    private func reset() {
        flightNumber = ""
        fieldFocused = false
        errorMessage = nil
        isLoading = false
        trackedFlight = nil
        lookup = nil
        fetchedAt = nil
        now = Date()
        SharedStore.clearTrackedFlight()
        SharedStore.clearCache()
        SharedStore.setPendingFlight(nil)
        SharedStore.setLoadingSince(nil)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func search() {
        guard let clean = SharedStore.setTrackedFlight(flightNumber) else {
            errorMessage = "Enter a flight number like UA1759 or AS673."
            return
        }
        errorMessage = nil
        flightNumber = ""
        fieldFocused = false
        trackedFlight = clean
        lookup = nil
        fetchedAt = nil
        // Drop old cached flights so the widget shows only the new search.
        SharedStore.clearCache()
        SharedStore.setLoadingSince(nil)
        SharedStore.setPendingFlight(clean)
        WidgetCenter.shared.reloadAllTimelines()

        Task {
            await refresh(force: true, showSpinner: true)
            SharedStore.setPendingFlight(nil)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    @MainActor
    private func refresh(force: Bool, showSpinner: Bool = false) async {
        guard let flight = trackedFlight else { return }
        if !force, let fetchedAt, Date().timeIntervalSince(fetchedAt) < 15 * 60 {
            return
        }
        if showSpinner || lookup == nil {
            isLoading = true
        }
        defer { isLoading = false }

        do {
            let result = try await FlightAPI.shared.fetch(flightNumber: flight)
            let stamp = Date()
            // Ignore the result if the user reset or searched another flight meanwhile.
            guard trackedFlight == flight else { return }
            SharedStore.saveCachedFlight(CachedFlight(lookup: result, fetchedAt: stamp), for: flight)
            lookup = result
            fetchedAt = stamp
            now = stamp
            errorMessage = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            if trackedFlight == flight, lookup == nil {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Card parts

private struct StatItem: Identifiable {
    let id = UUID()
    let label: String
    let value: String
    var detail: String? = nil
}

private struct InfoCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Guide

struct GuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Now put the widget on your Home Screen. The widget always shows the latest flight you search in the app.")
                        .font(.subheadline)
                }

                Section("Steps") {
                    step(1, "Go to the Home Screen and long-press an empty area.")
                    step(2, "Tap + in the corner, find Flidget, and add the widget.")
                    step(3, "Open the app and search for a flight. The widget updates to show it.")
                }

                Section {
                    Text("iOS does not let an app place a widget for you.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add the Widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(.tint)
                .frame(width: 20)
            Text(text)
        }
    }
}
