import FlightKit
import Foundation
import UserNotifications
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

    // Added later; optional so older saved files still load.
    /// You marked it as booked (turns on countdown and check-in reminders).
    var booked: Bool?
    /// Tell me when the trip costs this much or less.
    var targetPrice: Double?
    /// Already told you the target was hit (reset when it goes back above).
    var targetAlerted: Bool?
    /// The cheapest fare from nearby airports at the last check.
    var nearbyDeal: NearbyDeal?
    var lastNearbyCheck: Date?
    /// Every price check, oldest first. Older saved files don't have it.
    var priceHistory: [PricePoint]?
    /// Follow the cheapest flight on these dates instead of only the saved
    /// one. The trip's `flights` become whichever is cheapest at each check.
    var tracksRoute: Bool?

    var isBooked: Bool { booked ?? false }
    var watchesRoute: Bool { tracksRoute ?? false }

    /// Most points kept; the first (the saved price) always stays.
    static let maxHistory = 120

    /// The price over time, starting with the price when saved.
    var history: [PricePoint] {
        if let priceHistory, !priceHistory.isEmpty { return priceHistory }
        return savedPrice.map { [PricePoint(date: savedAt, price: $0)] } ?? []
    }

    /// Adds a check to the history. A same-day check at the same price only
    /// moves the last point's time, so a quiet week doesn't fill it up.
    mutating func record(_ price: Double, at date: Date = Date()) {
        var points = history
        if let last = points.last, last.price == price,
           Calendar.current.isDate(last.date, inSameDayAs: date), points.count > 1 {
            points[points.count - 1].date = date
        } else {
            points.append(PricePoint(date: date, price: price))
        }
        if points.count > Self.maxHistory {
            points.removeSubrange(1...(points.count - Self.maxHistory))
        }
        priceHistory = points
    }

    /// Lowest price seen, saved price included.
    var lowestPrice: Double? { history.map(\.price).min() }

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

/// One price check.
struct PricePoint: Codable, Hashable {
    var date: Date
    var price: Double
}

/// A cheaper way to take the same trip from nearby airports.
struct NearbyDeal: Codable, Hashable {
    var origin: String
    var destination: String
    var price: Double
}

/// Something worth a notification, found while refreshing prices.
struct TripAlert {
    enum Kind: String { case drop, jump, target, nearby }
    var kind: Kind
    var trip: SavedTrip
    var oldPrice: Double?
    var newPrice: Double
    var nearby: NearbyDeal?
}

/// A search you ran, to re-run from the search screen.
struct RecentSearch: Codable, Hashable, Identifiable {
    var origin: String
    var destination: String
    var departure: LocalDate
    var returnDate: LocalDate?
    /// Every airport searched at each end (home, a whole city). Older
    /// recents don't have them; `origin` / `destination` are the first.
    var origins: [String]? = nil
    var destinations: [String]? = nil

    var id: String { "\(origin)-\(destination)-\(departure.iso)-\(returnDate?.iso ?? "ow")" }
}

/// Saved trips and recent searches, kept in a JSON file on the phone.
@Observable
final class LibraryStore {
    /// One instance for the app, the background refresh and notifications.
    static let shared = LibraryStore()

    private struct Snapshot: Codable {
        var trips: [SavedTrip] = []
        var recents: [RecentSearch] = []

        init(trips: [SavedTrip] = [], recents: [RecentSearch] = []) {
            self.trips = trips
            self.recents = recents
        }

        /// One trip that can't be read (a damaged write, a field a newer
        /// build added) drops just that trip, not the whole library.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            trips = (try c.decodeIfPresent([Lenient<SavedTrip>].self, forKey: .trips) ?? []).compactMap(\.value)
            recents = (try c.decodeIfPresent([Lenient<RecentSearch>].self, forKey: .recents) ?? []).compactMap(\.value)
        }
    }

    /// Decodes one array element, or nothing if it can't be read.
    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws {
            value = try? Value(from: decoder)
        }
    }

    private(set) var trips: [SavedTrip] = []
    private(set) var recents: [RecentSearch] = []
    private(set) var isRefreshing = false

    private static let maxRecents = 10

    private static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("library.json")
    }()

    /// Writes happen here, one after another, off the main thread.
    private static let saver = DispatchQueue(label: "Tailwind.library-save", qos: .utility)

    init() {
        guard let data = try? Data(contentsOf: Self.fileURL) else { return }
        if let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            trips = snap.trips
            recents = snap.recents
        } else {
            // Unreadable as a whole. Keep a copy before the next save
            // replaces it, so saved trips can still be recovered.
            let backup = Self.fileURL.deletingLastPathComponent()
                .appendingPathComponent("library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? data.write(to: backup, options: .atomic)
        }
    }

    // MARK: Saved trips

    var upcoming: [SavedTrip] {
        trips.filter { !$0.isPast }.sorted { ($0.departureDate ?? LocalDate(year: 9999, month: 1, day: 1)) < ($1.departureDate ?? LocalDate(year: 9999, month: 1, day: 1)) }
    }

    /// Upcoming trips you haven't booked yet: prices are checked and alerted.
    var watching: [SavedTrip] { upcoming.filter { !$0.isBooked } }
    /// Upcoming trips you marked as booked.
    var booked: [SavedTrip] { upcoming.filter(\.isBooked) }

    // MARK: Unseen alerts (app icon + tab badge)

    private static let unseenKey = "unseenAlerts"
    private(set) var unseenAlerts = UserDefaults.standard.integer(forKey: LibraryStore.unseenKey)

    func addUnseen(_ count: Int) {
        guard count > 0 else { return }
        unseenAlerts += count
        UserDefaults.standard.set(unseenAlerts, forKey: Self.unseenKey)
        UNUserNotificationCenter.current().setBadgeCount(unseenAlerts)
    }

    func clearUnseen() {
        guard unseenAlerts != 0 else { return }
        unseenAlerts = 0
        UserDefaults.standard.set(0, forKey: Self.unseenKey)
        UNUserNotificationCenter.current().setBadgeCount(0)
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
            var trip = SavedTrip(query: query, flights: flights, savedPrice: flights.last?.price)
            if let price = trip.savedPrice { trip.priceHistory = [PricePoint(date: trip.savedAt, price: price)] }
            trips.append(trip)
        }
        persist()
    }

    func remove(_ id: UUID) {
        trips.removeAll { $0.id == id }
        persist()
    }

    func setBooked(_ id: UUID, _ booked: Bool) {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return }
        trips[i].booked = booked
        persist()
    }

    func setTarget(_ id: UUID, _ price: Double?) {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return }
        trips[i].targetPrice = price
        trips[i].targetAlerted = nil
        persist()
    }

    /// Turns following the cheapest flight on or off, and checks the trip
    /// right away when it's turned on.
    func setTracksRoute(_ id: UUID, _ on: Bool) {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return }
        trips[i].tracksRoute = on ? true : nil
        persist()
        if on {
            Task {
                let alerts = await refreshPrices(only: id)
                Notifier.post(alerts)
            }
        }
    }

    func trip(_ id: UUID) -> SavedTrip? { trips.first { $0.id == id } }

    /// Re-runs each upcoming trip's search and looks for the same flights.
    /// Returns what changed enough to notify about.
    ///
    /// - Parameters:
    ///   - limit: Check at most this many trips (least recently checked first).
    ///   - checkNearby: Also look for the same trip from nearby airports,
    ///     at most once a day per trip.
    ///   - only: Check just this trip (after you change how it's watched).
    @discardableResult
    func refreshPrices(limit: Int = .max, checkNearby: Bool = false, only: UUID? = nil) async -> [TripAlert] {
        guard !isRefreshing else { return [] }
        isRefreshing = true
        defer {
            isRefreshing = false
            persist()
        }
        var alerts: [TripAlert] = []
        let queue = upcoming
            .filter { !$0.isBooked && (only == nil || $0.id == only) }
            .sorted { ($0.lastChecked ?? .distantPast) < ($1.lastChecked ?? .distantPast) }
            .prefix(limit)

        for trip in queue {
            do {
                let found = try await currentFare(for: trip)
                guard let i = trips.firstIndex(where: { $0.id == trip.id }) else { continue }
                let before = trips[i].currentPrice
                if let found {
                    let price = found.price
                    trips[i].latestPrice = price
                    // Keep the stored flights current too (new fare and
                    // seats, or a new cheapest flight for a route watch):
                    // the trip screen, widget and list read them.
                    trips[i].flights = found.flights
                    trips[i].unavailable = false
                    trips[i].record(price)
                    alerts += priceAlerts(for: trips[i], before: before, now: price)
                    if let goal = trips[i].targetPrice {
                        if price <= goal {
                            if trips[i].targetAlerted != true {
                                alerts.append(TripAlert(kind: .target, trip: trips[i], oldPrice: before, newPrice: price))
                                trips[i].targetAlerted = true
                            }
                        } else {
                            trips[i].targetAlerted = nil
                        }
                    }
                } else {
                    trips[i].unavailable = true
                }
                trips[i].lastChecked = Date()
            } catch {
                // No connection: every other trip would fail the same way,
                // and slowly. Stop and try again on the next refresh.
                if SearchFailure.isOffline(error) { break }
                continue
            }
            try? await Task.sleep(nanoseconds: 400_000_000)

            var wide = trip.query
            wide.outboundWindow = TimeWindow()
            wide.returnWindow = TimeWindow()
            if checkNearby, let alert = await checkNearbyDeal(trip.id, query: wide) {
                alerts.append(alert)
            }
        }
        return alerts
    }

    /// The trip's flights and total as they stand now, or `nil` when they're
    /// gone (the saved flight left the board, or nothing flies those dates).
    private func currentFare(for trip: SavedTrip) async throws -> (flights: [Flight], price: Double)? {
        if trip.watchesRoute {
            // Any flight on these dates, keeping the times and stops you
            // searched with. The cheapest outbound's price is already the
            // cheapest round-trip total, so its cheapest return completes it.
            let q = trip.query
            guard let out = try await flightClient.searchOutbound(q).cheapestFirst.first(where: { $0.price != nil })
            else { return nil }
            guard q.returnDate != nil else { return out.price.map { ([out], $0) } }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let back = try await flightClient.searchReturns(q, outbound: out).cheapestFirst
                .first(where: { $0.price != nil }), let price = back.price else { return nil }
            return ([out, back], price)
        }

        // These exact flights. Times are dropped so a flight that moved a
        // little is still found.
        var q = trip.query
        q.outboundWindow = TimeWindow()
        q.returnWindow = TimeWindow()
        guard !trip.flights.isEmpty else { return nil }
        let results: SearchResults
        if trip.isRoundTrip {
            results = try await flightClient.searchReturns(q, outbound: trip.flights[0])
        } else {
            results = try await flightClient.searchOutbound(q)
        }
        let target = trip.flights[trip.flights.count - 1]
        guard let match = results.flights.first(where: { $0.id == target.id }), let price = match.price else { return nil }
        var flights = trip.flights
        flights[flights.count - 1] = match
        return (flights, price)
    }

    private func priceAlerts(for trip: SavedTrip, before: Double?, now: Double) -> [TripAlert] {
        guard let before, before != now else { return [] }
        let change = now - before
        if change < 0, -change >= max(10, before * 0.03) {
            return [TripAlert(kind: .drop, trip: trip, oldPrice: before, newPrice: now)]
        }
        if change > 0, change >= max(25, before * 0.08) {
            return [TripAlert(kind: .jump, trip: trip, oldPrice: before, newPrice: now)]
        }
        return []
    }

    /// Same dates from nearby airports. Once a day per trip.
    private func checkNearbyDeal(_ id: UUID, query: FlightQuery) async -> TripAlert? {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return nil }
        if let last = trips[i].lastNearbyCheck, Date().timeIntervalSince(last) < 20 * 3600 { return nil }
        // A failed search (offline, throttled) doesn't count as today's check.
        guard let results = try? await flightClient.searchNearby(query),
              let j = trips.firstIndex(where: { $0.id == id }) else { return nil }
        trips[j].lastNearbyCheck = Date()
        guard let best = results.cheapestFirst.first, let price = best.price,
              let current = trips[j].currentPrice else { return nil }
        let deal = NearbyDeal(origin: best.origin ?? "", destination: best.destination ?? "", price: price)
        let saving = current - price
        guard saving >= max(30, current * 0.05) else {
            trips[j].nearbyDeal = nil
            return nil
        }
        let isNew = trips[j].nearbyDeal.map { abs($0.price - price) >= 10 || $0.origin != deal.origin } ?? true
        trips[j].nearbyDeal = deal
        return isNew ? TripAlert(kind: .nearby, trip: trips[j], oldPrice: current, newPrice: price, nearby: deal) : nil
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

    /// Waits until queued saves are on disk (before a background run ends
    /// and iOS suspends the app).
    func finishSaving() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Self.saver.async { done.resume() }
        }
    }

    private func persist() {
        // Encoding a few saved trips is quick; the atomic file write isn't,
        // and it ran on the main thread on every save, star tap and price check.
        let snap = Snapshot(trips: trips, recents: recents)
        if let data = try? JSONEncoder().encode(snap) {
            let url = Self.fileURL
            Self.saver.async { try? data.write(to: url, options: .atomic) }
        }
        WidgetBridge.publish(upcoming)
        Notifier.scheduleTripReminders(for: upcoming)
    }
}
