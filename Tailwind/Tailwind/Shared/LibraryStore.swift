import FlightKit
import Foundation
import Observation

/// A saved itinerary (one flight for one-way; outbound + return for round trip).
struct SavedTrip: Codable, Hashable, Identifiable {
    var id = UUID()
    var savedAt = Date()
    /// The exact query the trip came from (airports narrowed for nearby picks).
    var query: FlightQuery
    var flights: [Flight]
    /// Trip total when saved (return prices are round-trip totals).
    var savedPrice: Double?
    /// Trip total at the last refresh.
    var latestPrice: Double?
    var lastChecked: Date?
    /// The last refresh couldn't find these exact flights.
    var unavailable = false

    static func key(_ flights: [Flight]) -> String { flights.map(\.id).joined(separator: "|") }
    var key: String { Self.key(flights) }

    var isRoundTrip: Bool { flights.count > 1 }
    var origin: String { flights.first?.origin ?? query.origins.first ?? "" }
    var destination: String { flights.first?.destination ?? query.destinations.first ?? "" }
    var departureDate: LocalDate? { flights.first?.departure?.date }
    var returnDate: LocalDate? { isRoundTrip ? flights.last?.departure?.date : nil }
    var currentPrice: Double? { latestPrice ?? savedPrice }
    var currency: String { flights.last?.currency ?? query.currency }

    /// Positive = got more expensive since saving.
    var priceChange: Double? {
        guard let latest = latestPrice, let saved = savedPrice, latest != saved else { return nil }
        return latest - saved
    }

    var isPast: Bool {
        guard let d = departureDate else { return false }
        return d < LocalDate(Date())
    }

    /// One airline across the whole trip, if there is one (for tile color).
    var soleAirline: String? {
        let codes = Set(flights.flatMap { $0.legs.map(\.airlineCode) })
        return codes.count == 1 ? codes.first : nil
    }

    var mainAirline: String? {
        soleAirline ?? flights.first?.primaryAirlineCode ?? flights.first?.legs.first?.airlineCode
    }
}

/// A search you ran, to re-run from the search screen.
struct RecentSearch: Codable, Hashable, Identifiable {
    var origin: String
    var destination: String
    var departure: LocalDate
    var returnDate: LocalDate?

    var id: String { "\(origin)-\(destination)-\(departure.iso)-\(returnDate?.iso ?? "ow")" }
}

/// Saved trips and recent searches, kept in a JSON file on the phone.
@Observable
final class LibraryStore {
    private struct Snapshot: Codable {
        var trips: [SavedTrip] = []
        var recents: [RecentSearch] = []
    }

    private(set) var trips: [SavedTrip] = []
    private(set) var recents: [RecentSearch] = []
    private(set) var isRefreshing = false

    private static let maxRecents = 10

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("library.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            trips = snap.trips
            recents = snap.recents
        }
    }

    // MARK: Saved trips

    var upcoming: [SavedTrip] {
        trips.filter { !$0.isPast }.sorted { ($0.departureDate ?? LocalDate(year: 9999, month: 1, day: 1)) < ($1.departureDate ?? LocalDate(year: 9999, month: 1, day: 1)) }
    }

    var past: [SavedTrip] {
        trips.filter(\.isPast).sorted { ($0.departureDate ?? LocalDate(year: 1, month: 1, day: 1)) > ($1.departureDate ?? LocalDate(year: 1, month: 1, day: 1)) }
    }

    func isSaved(_ flights: [Flight]) -> Bool {
        let key = SavedTrip.key(flights)
        return trips.contains { $0.key == key }
    }

    func toggle(query: FlightQuery, flights: [Flight]) {
        let key = SavedTrip.key(flights)
        if let i = trips.firstIndex(where: { $0.key == key }) {
            trips.remove(at: i)
        } else {
            trips.append(SavedTrip(query: query, flights: flights, savedPrice: flights.last?.price))
        }
        persist()
    }

    func remove(_ id: UUID) {
        trips.removeAll { $0.id == id }
        persist()
    }

    /// Re-runs each upcoming trip's search and looks for the same flights.
    func refreshPrices() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            persist()
        }
        for trip in upcoming {
            var q = trip.query
            q.outboundWindow = TimeWindow()
            q.returnWindow = TimeWindow()
            do {
                let results: SearchResults
                let target: Flight
                if trip.isRoundTrip {
                    results = try await flightClient.searchReturns(q, outbound: trip.flights[0])
                    target = trip.flights[trip.flights.count - 1]
                } else {
                    results = try await flightClient.searchOutbound(q)
                    target = trip.flights[0]
                }
                guard let i = trips.firstIndex(where: { $0.id == trip.id }) else { continue }
                if let match = results.flights.first(where: { $0.id == target.id }) {
                    trips[i].latestPrice = match.price
                    trips[i].unavailable = false
                } else {
                    trips[i].unavailable = true
                }
                trips[i].lastChecked = Date()
            } catch {
                continue
            }
            // Be gentle with Google between requests.
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
    }

    // MARK: Recent searches

    func addRecent(_ search: RecentSearch) {
        recents.removeAll { $0.id == search.id }
        recents.insert(search, at: 0)
        if recents.count > Self.maxRecents { recents.removeLast(recents.count - Self.maxRecents) }
        persist()
    }

    func removeRecents(at offsets: IndexSet) {
        for i in offsets.sorted(by: >) where recents.indices.contains(i) {
            recents.remove(at: i)
        }
        persist()
    }

    func clearRecents() {
        recents.removeAll()
        persist()
    }

    // MARK: Persistence

    private func persist() {
        let snap = Snapshot(trips: trips, recents: recents)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}
