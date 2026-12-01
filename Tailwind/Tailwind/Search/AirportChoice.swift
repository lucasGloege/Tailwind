import FlightKit
import Foundation

/// One end of a search: a single airport, or several searched together
/// (your home airports, or every airport in a city like Chicago).
struct AirportChoice: Hashable {
    /// The first is the one shown on the ticket and the map's main dot.
    var airports: [Airport]
    /// "Home", "Chicago"… `nil` for a single airport.
    var areaName: String?
    /// The place you're really going when it has no airport of its own
    /// ("Lake Tahoe" for RNO).
    var nearTo: String?

    init(_ airport: Airport) {
        airports = [airport]
        areaName = nil
    }

    init?(airports: [Airport], areaName: String?) {
        guard !airports.isEmpty else { return nil }
        self.airports = airports
        self.areaName = airports.count > 1 ? areaName : nil
    }

    /// Your home airports, all searched together.
    static func home(_ codes: [String]) -> AirportChoice? {
        AirportChoice(airports: codes.compactMap { Directory.airport($0) }, areaName: "Home")
    }

    /// A country, a city's airports, or the nearest ones to a town.
    static func place(_ place: PlaceResolver.Place, nearTo: String? = nil) -> AirportChoice? {
        var choice = AirportChoice(airports: place.codes.compactMap { Directory.airport($0) }, areaName: place.name)
        choice?.nearTo = nearTo
        return choice
    }

    static func metro(_ metro: Directory.Metro) -> AirportChoice? {
        AirportChoice(airports: metro.codes.compactMap { Directory.airport($0) }, areaName: metro.name)
    }

    /// From saved codes (a recent search): an area if there are several.
    static func saved(_ codes: [String], home: [String]) -> AirportChoice? {
        let airports = codes.compactMap { Directory.airport($0) }
        guard airports.count > 1 else { return airports.first.map { AirportChoice($0) } }
        if Set(codes) == Set(home) { return AirportChoice(airports: airports, areaName: "Home") }
        let metro = Directory.metros.first { Set($0.codes) == Set(codes) }
        return AirportChoice(airports: airports, areaName: metro?.name)
    }

    var main: Airport { airports[0] }
    var codes: [String] { airports.map(\.code) }
    var isArea: Bool { airports.count > 1 }
    var others: [Airport] { Array(airports.dropFirst()) }

    /// Big line on the ticket: the city.
    var title: String {
        // A country or city area by its name; home by the main city.
        if isArea, let areaName, areaName != "Home" { return areaName }
        return main.city ?? main.name
    }

    /// Small line on the ticket: the airport, or what else is searched
    /// ("+ San Jose (SJC)", "+ MDW", "+ LGA, EWR").
    var subtitle: String? {
        if let nearTo { return "Nearest to \(nearTo)" }
        guard isArea else { return main.city == nil ? nil : main.name }
        if others.count == 1, let other = others.first {
            return "+ \(other.city ?? other.name) (\(other.code))"
        }
        return "+ " + others.map(\.code).joined(separator: ", ")
    }

    /// "SFO + SJC", "ORD + MDW".
    var codesText: String { codes.joined(separator: " + ") }
}
