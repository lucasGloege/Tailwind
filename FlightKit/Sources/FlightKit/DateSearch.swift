import Foundation

/// The cheapest fare for one set of travel dates.
public struct DatePrice: Sendable, Hashable {
    public enum Outcome: Sendable, Hashable {
        /// The cheapest trip total that day (round-trip total for round trips).
        case price(Double)
        /// Google answered, but nothing matched (no flights, or none in the
        /// times and stops asked for).
        case noFlights
        /// That date's search didn't load.
        case failed
    }

    public var departure: LocalDate
    public var returnDate: LocalDate?
    public var outcome: Outcome
    public var currency: String

    public init(departure: LocalDate, returnDate: LocalDate?, outcome: Outcome, currency: String) {
        self.departure = departure
        self.returnDate = returnDate
        self.outcome = outcome
        self.currency = currency
    }

    public var price: Double? {
        if case let .price(p) = outcome { return p }
        return nil
    }
}

/// Prices a range of dates. Port of fli's `SearchDates` (`fli/search/dates.py`).
///
/// Google's calendar endpoint (`GetCalendarGraph`) now needs a
/// browser-signed header, so fli 0.11 prices every date with its own search
/// page, and so does this. Each date is a full search (about 2 MB), so keep
/// sweeps short: a few days either side of a date, not a year.
extension FlightSearchClient {
    /// Most dates one sweep may price.
    public static let maxDatesPerSweep = 31

    /// Failed dates, before any date loads, that end a sweep. A blocked
    /// client fails every date the same way, so there's no point paying for
    /// the rest. Once one date loads, later failures only cost their own date.
    public static let sweepFailureThreshold = 3

    /// Departure dates `days` either side of the query's, leaving out the
    /// query's own date and any date before `today`. For round trips the stay
    /// length is kept, so each departure has its own return.
    public nonisolated static func nearbyDepartures(
        around query: FlightQuery, days: Int, today: LocalDate = LocalDate(Date())
    ) -> [LocalDate] {
        guard days > 0 else { return [] }
        return (-days...days)
            .filter { $0 != 0 }
            .map { query.departureDate.addingDays($0) }
            .filter { $0 >= today }
    }

    /// Prices each departure date, keeping the query's stay length for round
    /// trips, and its airports, travelers, cabin, times and stops.
    ///
    /// Prices arrive as each date finishes, not in date order. The stream
    /// ends early with an error when Google throttles, asks to verify the
    /// device, or rejects the client, or the device is offline, since every later date would fail the
    /// same way and more requests make the block last longer.
    ///
    /// - Parameters:
    ///   - departures: Dates to price; duplicates are dropped. At most
    ///     `maxDatesPerSweep`.
    ///   - concurrency: Searches in flight at once. Two keeps Google calm.
    public nonisolated func searchDates(
        _ query: FlightQuery, departures: [LocalDate], concurrency: Int = 2
    ) -> AsyncThrowingStream<DatePrice, Error> {
        var seen = Set<LocalDate>()
        let dates = departures.filter { seen.insert($0).inserted }
        let nights = query.returnDate.map { query.departureDate.days(until: $0) }
        let width = max(1, concurrency)

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.validate(query)
                    guard dates.count <= Self.maxDatesPerSweep else {
                        throw FlightSearchError.invalidQuery(
                            "That's \(dates.count) dates; one sweep prices at most \(Self.maxDatesPerSweep).")
                    }
                    var health = SweepHealth(threshold: Self.sweepFailureThreshold)
                    try await withThrowingTaskGroup(of: (DatePrice, FlightSearchError?).self) { group in
                        var queue = dates[...]
                        // Start `width` searches, then one more as each finishes.
                        for _ in 0..<width {
                            guard let day = queue.popFirst() else { break }
                            group.addTask { await self.price(query, departure: day, nights: nights) }
                        }
                        while let item = try await group.next() {
                            let (price, error) = item
                            if let error {
                                if error.endsSweep { throw error }
                                health.recordFailure(error)
                                if let fatal = health.stopReason { throw fatal }
                            } else {
                                health.recordSuccess()
                            }
                            continuation.yield(price)
                            if let day = queue.popFirst() {
                                group.addTask { await self.price(query, departure: day, nights: nights) }
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// One date's search. Errors come back as a value, so the sweep decides
    /// whether one bad date ends it.
    private func price(_ query: FlightQuery, departure: LocalDate, nights: Int?) async -> (DatePrice, FlightSearchError?) {
        var q = query
        q.departureDate = departure
        q.returnDate = nights.map { departure.addingDays($0) }
        func result(_ outcome: DatePrice.Outcome) -> DatePrice {
            DatePrice(departure: departure, returnDate: q.returnDate, outcome: outcome, currency: query.currency)
        }
        do {
            let flights = try await searchOutbound(q).flights
            if let cheapest = flights.compactMap(\.price).min() {
                return (result(.price(cheapest)), nil)
            }
            return (result(.noFlights), nil)
        } catch let error as FlightSearchError {
            return (result(.failed), error)
        } catch {
            // Network errors and timeouts: this date only.
            return (result(.failed), .noPayload)
        }
    }
}

extension FlightSearchError {
    /// Errors that would repeat on every date, so the sweep stops at once.
    var endsSweep: Bool {
        switch self {
        case .throttled, .verificationRequired, .unsupportedClient, .invalidQuery, .offline: return true
        case .http, .noPayload, .parseFailed, .unreachable: return false
        }
    }
}

/// The sweep's circuit breaker: armed until the first date loads.
struct SweepHealth {
    let threshold: Int
    private(set) var failures = 0
    private(set) var loaded = false
    private var lastError: FlightSearchError?

    init(threshold: Int) { self.threshold = threshold }

    mutating func recordSuccess() { loaded = true }

    mutating func recordFailure(_ error: FlightSearchError) {
        failures += 1
        lastError = error
    }

    /// Set once enough dates failed before any loaded.
    var stopReason: FlightSearchError? {
        guard !loaded, failures >= threshold else { return nil }
        return lastError
    }
}
