import Foundation

enum FlightAPIError: LocalizedError {
    case invalidFlightNumber
    case notFound
    case server(Int)
    case network
    case decoding

    var errorDescription: String? {
        switch self {
        case .invalidFlightNumber:
            return "Enter a flight number like UA1759 or AS673."
        case .notFound:
            return "Flight not found."
        case .server(let code):
            return "Flight service error (\(code))."
        case .network:
            return "No connection. Showing the last saved data."
        case .decoding:
            return "Could not read the flight data."
        }
    }
}

/// Thin client for planedata.io. No API key, non-commercial use, credit OpenSky.
struct FlightAPI {
    static let shared = FlightAPI()

    private let baseURL = URL(string: "https://planedata.io/api/callsign/")!

    /// Upper-case letters and digits only. Accepts IATA (UA1759) and ICAO (UAL1759) forms.
    static func normalize(_ raw: String) -> String? {
        let cleaned = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        guard cleaned.count >= 3, cleaned.count <= 8 else { return nil }
        return cleaned
    }

    func fetch(flightNumber: String) async throws -> FlightLookup {
        guard let clean = Self.normalize(flightNumber) else {
            throw FlightAPIError.invalidFlightNumber
        }

        var request = URLRequest(url: baseURL.appendingPathComponent(clean))
        request.timeoutInterval = 15
        request.setValue("Flidget/1.0 (personal iOS widget)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw FlightAPIError.network
        }

        guard let http = response as? HTTPURLResponse else { throw FlightAPIError.network }
        switch http.statusCode {
        case 200...299:
            break
        case 404:
            throw FlightAPIError.notFound
        default:
            throw FlightAPIError.server(http.statusCode)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(FlightLookup.self, from: data)
        } catch {
            throw FlightAPIError.decoding
        }
    }
}
