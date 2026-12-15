import AppIntents
import WidgetKit

/// A saved flight, shown as an option in the widget's Edit Widget sheet.
struct FlightEntity: AppEntity {
    let id: String

    var number: String { id }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", subtitle: "Saved flight")
    }

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Flight")
    }

    static var defaultQuery = FlightEntityQuery()

    init(number: String) {
        self.id = number
    }

    init(id: String) {
        self.id = id
    }
}

struct FlightEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [FlightEntity] {
        SharedStore.savedFlights
            .filter { identifiers.contains($0) }
            .map { FlightEntity(number: $0) }
    }

    func suggestedEntities() async throws -> [FlightEntity] {
        SharedStore.savedFlights.map { FlightEntity(number: $0) }
    }

    func defaultResult() async -> FlightEntity? {
        SharedStore.savedFlights.first.map { FlightEntity(number: $0) }
    }
}

struct SelectFlightIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Select Flight"
    static var description = IntentDescription("Pick the saved flight this widget shows.")

    @Parameter(title: "Flight")
    var flight: FlightEntity?

    init() {}
}
