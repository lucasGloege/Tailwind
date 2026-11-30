import FlightKit
import SwiftUI

// MARK: - Cabin and travelers

extension CabinClass {
    var title: String {
        switch self {
        case .economy: "Economy"
        case .premiumEconomy: "Premium economy"
        case .business: "Business"
        case .first: "First"
        }
    }
}

extension Passengers {
    /// "1 adult", "2 adults, 1 child".
    var summary: String {
        var parts = ["\(adults) adult\(adults == 1 ? "" : "s")"]
        if children > 0 { parts.append("\(children) child\(children == 1 ? "" : "ren")") }
        let infants = infantsOnLap + infantsInSeat
        if infants > 0 { parts.append("\(infants) infant\(infants == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }

    /// "1 traveler", "3 travelers".
    var shortSummary: String { total == 1 ? "1 traveler" : "\(total) travelers" }
}

extension EnvironmentValues {
    /// How many people the prices on screen are for (they're totals).
    @Entry var travelerCount: Int = 1
}

extension Format {
    /// "$421 each" when a price covers more than one traveler.
    static func perPerson(_ total: Double?, travelers: Int, currency: String) -> String? {
        guard travelers > 1, let total else { return nil }
        return "\(price(total / Double(travelers), currency: currency)) each"
    }
}

// MARK: - Layover check

/// A verdict on one connection.
struct LayoverVerdict {
    enum Level { case tight, comfortable, long }

    var airport: String
    var minutes: Int
    var level: Level
    var overnight: Bool
    var changeOfAirport: Bool
    /// Arriving and leaving on different tickets: you collect bags and check in again.
    var selfTransfer: Bool

    var label: String {
        switch level {
        case .tight: "Tight"
        case .comfortable: "Comfortable"
        case .long: overnight ? "Overnight" : "Long"
        }
    }

    var color: Color {
        switch level {
        case .tight: Theme.warning
        case .comfortable: Theme.priceDown
        case .long: Theme.secondary
        }
    }

    /// Something worth a warning, beyond the timing.
    var redFlag: String? {
        if changeOfAirport { return "Airport change" }
        if selfTransfer { return "Self-transfer" }
        return nil
    }

    static func check(_ flight: Flight) -> [LayoverVerdict] {
        let codes = [flight.origin, flight.destination].compactMap { $0 } + flight.layovers.map(\.airport)
        let international = Set(codes.compactMap { Directory.airport($0)?.country }).count > 1
        let tightLimit = international ? 90 : 45
        return flight.layovers.enumerated().map { index, layover in
            let level: Level
            if layover.durationMinutes < tightLimit || layover.changeOfAirport && layover.durationMinutes < 180 {
                level = .tight
            } else if layover.durationMinutes > 300 || layover.overnight {
                level = .long
            } else {
                level = .comfortable
            }
            // Separate tickets: the change between airlines is where you're on your own.
            let switchesAirline = flight.legs.indices.contains(index + 1)
                && flight.legs[index].airlineCode != flight.legs[index + 1].airlineCode
            return LayoverVerdict(
                airport: layover.airport,
                minutes: layover.durationMinutes,
                level: level,
                overnight: layover.overnight,
                changeOfAirport: layover.changeOfAirport,
                selfTransfer: flight.isSeparateTickets && switchesAirline
            )
        }
    }
}

// MARK: - Basic economy

enum BasicEconomy {
    /// Airlines that sell basic economy (or "light") fares; Google's cheapest
    /// economy price for them is often that fare. Google's page doesn't say
    /// which fare it is, so this is a hint, never a fact.
    private static let airlines: Set<String> = [
        "DL", "UA", "AA", "AS", "B6", "WN", "HA", "AC", "WS",
        "LH", "LX", "OS", "KL", "AF", "BA", "IB", "VS", "SK", "AY", "TP",
    ]

    static func mayApply(to flights: [Flight], cabin: CabinClass) -> Bool {
        guard cabin == .economy else { return false }
        return flights.contains { flight in flight.legs.contains { airlines.contains($0.airlineCode) } }
    }

    static let note = "May be basic economy: check the fare type before you book (seat choice, carry-on, changes)."
}
