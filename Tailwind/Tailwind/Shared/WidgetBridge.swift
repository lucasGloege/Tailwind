import FlightKit
import Foundation
import WidgetKit

/// What the departure board widget shows. The widget keeps an identical
/// copy of this type (it can't see the app's code), so keep them in sync.
struct BoardSnapshot: Codable {
    struct Row: Codable {
        var id: String
        var origin: String
        var destination: String
        var dates: String
        var fare: String
        var status: String
        /// "down", "up", "same", "gone" or "booked".
        var trend: String
        /// Brand color of the main airline, as hex.
        var color: String
        /// Main airline's IATA code, shown on the chip.
        var airline: String
    }

    var rows: [Row]
    var updated: Date
}

/// Shares the saved trips with the widget through the App Group.
enum WidgetBridge {
    static let appGroup = "group.com.lucasgloege.tailwind"
    static let fileName = "board.json"

    static func publish(_ trips: [SavedTrip]) {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return }
        let rows = trips.prefix(8).map { trip -> BoardSnapshot.Row in
            let trend: String
            let status: String
            if trip.isBooked {
                trend = "booked"; status = "Booked"
            } else if trip.unavailable {
                trend = "gone"; status = "Gone"
            } else if let change = trip.priceChange {
                trend = change > 0 ? "up" : "down"
                status = (change > 0 ? "▲" : "▼") + Format.price(abs(change), currency: trip.currency)
            } else {
                trend = "same"; status = "Saved"
            }
            let dep = trip.departureDate?.shortString ?? ""
            let dates = trip.returnDate.map { "\(dep)–\($0.shortString)" } ?? dep
            return BoardSnapshot.Row(
                id: trip.id.uuidString,
                origin: trip.origin,
                destination: trip.destination,
                dates: dates,
                fare: Format.price(trip.currentPrice, currency: trip.currency),
                status: status,
                trend: trend,
                color: String(format: "%06X", AirlineBrand.hex(for: trip.mainAirline ?? "") ?? 0xFF6B2C),
                airline: trip.mainAirline ?? ""
            )
        }
        let snapshot = BoardSnapshot(rows: Array(rows), updated: Date())
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
