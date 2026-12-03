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

    private static let writer = DispatchQueue(label: "Tailwind.widget-save", qos: .utility)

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
            let url = dir.appendingPathComponent(fileName)
            // Off the main thread: it runs on every library save.
            writer.async {
                try? data.write(to: url, options: .atomic)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        cacheLogos(Set(rows.map(\.airline)), in: dir)
    }

    /// Widgets can't download images, so the app saves each airline's logo
    /// into the App Group for the widget to read.
    private static func cacheLogos(_ codes: Set<String>, in dir: URL) {
        let folder = dir.appendingPathComponent("logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let missing = codes.filter { code in
            !code.isEmpty && !FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(code).png").path)
        }
        guard !missing.isEmpty else { return }
        Task {
            var saved = false
            for code in missing {
                guard let url = AirlineBrand.logoURL(for: code),
                      let (data, response) = try? await URLSession.shared.data(from: url),
                      (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { continue }
                try? data.write(to: folder.appendingPathComponent("\(code).png"), options: .atomic)
                saved = true
            }
            if saved { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}
