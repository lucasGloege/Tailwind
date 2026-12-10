import Foundation

// MARK: - Dates

/// A calendar date with no time zone attached (flights are always shown in
/// the local time of the airport).
public struct LocalDate: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses `yyyy-MM-dd`.
    public init?(_ string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// The calendar day of `date` in the given time zone.
    public init(_ date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { iso }

    public static func < (a: LocalDate, b: LocalDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

/// A wall-clock date and time at an airport.
public struct LocalDateTime: Hashable, Comparable, Sendable, Codable {
    public var date: LocalDate
    public var hour: Int
    public var minute: Int

    public init(date: LocalDate, hour: Int, minute: Int) {
        self.date = date
        self.hour = hour
        self.minute = minute
    }

    /// Minutes since midnight, used for time-window filters.
    public var minuteOfDay: Int { hour * 60 + minute }

    /// Treats the wall time as UTC so two times at the *same* airport can be
    /// subtracted (used for layovers).
    var utcDate: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let comps = DateComponents(year: date.year, month: date.month, day: date.day, hour: hour, minute: minute)
        return calendar.date(from: comps) ?? .distantPast
    }

    public static func < (a: LocalDateTime, b: LocalDateTime) -> Bool {
        (a.date, a.minuteOfDay) < (b.date, b.minuteOfDay)
    }
}

// MARK: - Query

public enum TripType: Sendable, Hashable {
    case oneWay
    case roundTrip
}

public enum CabinClass: Int, Sendable, Hashable, CaseIterable, Codable {
    case economy = 1
    case premiumEconomy = 2
    case business = 3
    case first = 4
}

public enum MaxStops: Int, Sendable, Hashable, CaseIterable, Codable {
    case any = 0
    case nonstop = 1
    case oneOrFewer = 2
    case twoOrFewer = 3

    /// Zero-based stop ceiling for `tfs` field 3.5; `nil` = unconstrained.
    var tfsValue: UInt64? { self == .any ? nil : UInt64(rawValue - 1) }

    /// Most stops a flight may make; `nil` = any number.
    public var limit: Int? { self == .any ? nil : rawValue - 1 }

    /// Google usually applies the limit itself; this backs it up, since a
    /// stop limit the page ignored would show flights you asked to skip.
    public func allows(_ flight: Flight) -> Bool {
        guard let limit else { return true }
        return flight.stops <= limit
    }
}

public struct Passengers: Sendable, Hashable, Codable {
    public var adults: Int
    public var children: Int
    public var infantsOnLap: Int
    public var infantsInSeat: Int

    public init(adults: Int = 1, children: Int = 0, infantsOnLap: Int = 0, infantsInSeat: Int = 0) {
        self.adults = adults
        self.children = children
        self.infantsOnLap = infantsOnLap
        self.infantsInSeat = infantsInSeat
    }

    public var total: Int { adults + children + infantsOnLap + infantsInSeat }

    /// `tfs` field 8 codes, one per traveller (1 adult, 2 child, 3 lap infant, 4 seat infant).
    var codes: [UInt64] {
        let codes = Array(repeating: UInt64(1), count: max(adults, 0))
            + Array(repeating: 2, count: max(children, 0))
            + Array(repeating: 3, count: max(infantsOnLap, 0))
            + Array(repeating: 4, count: max(infantsInSeat, 0))
        return codes.isEmpty ? [1] : codes
    }
}

/// Departure / arrival limits for one leg of the trip, in minutes since
/// midnight local time. `nil` means no limit.
public struct TimeWindow: Sendable, Hashable, Codable {
    public var departAfter: Int?
    public var departBefore: Int?
    public var arriveAfter: Int?
    public var arriveBefore: Int?

    public init(departAfter: Int? = nil, departBefore: Int? = nil, arriveAfter: Int? = nil, arriveBefore: Int? = nil) {
        self.departAfter = departAfter
        self.departBefore = departBefore
        self.arriveAfter = arriveAfter
        self.arriveBefore = arriveBefore
    }

    public var isEmpty: Bool {
        departAfter == nil && departBefore == nil && arriveAfter == nil && arriveBefore == nil
    }

    public func allows(_ flight: Flight) -> Bool {
        guard let first = flight.legs.first, let last = flight.legs.last else { return false }
        let dep = first.departure.minuteOfDay
        let arr = last.arrival.minuteOfDay
        if let v = departAfter, dep < v { return false }
        if let v = departBefore, dep > v { return false }
        if let v = arriveAfter, arr < v { return false }
        if let v = arriveBefore, arr > v { return false }
        return true
    }
}

public struct FlightQuery: Sendable, Hashable, Codable {
    /// IATA codes. Several airports may be given for either end.
    public var origins: [String]
    public var destinations: [String]
    public var departureDate: LocalDate
    /// `nil` for one-way.
    public var returnDate: LocalDate?
    public var passengers: Passengers
    public var cabin: CabinClass
    public var maxStops: MaxStops
    public var outboundWindow: TimeWindow
    public var returnWindow: TimeWindow
    public var currency: String
    public var language: String
    public var country: String

    public init(
        origins: [String],
        destinations: [String],
        departureDate: LocalDate,
        returnDate: LocalDate? = nil,
        passengers: Passengers = Passengers(),
        cabin: CabinClass = .economy,
        maxStops: MaxStops = .any,
        outboundWindow: TimeWindow = TimeWindow(),
        returnWindow: TimeWindow = TimeWindow(),
        currency: String = "USD",
        language: String = "en",
        country: String = "US"
    ) {
        self.origins = origins.map { $0.uppercased() }
        self.destinations = destinations.map { $0.uppercased() }
        self.departureDate = departureDate
        self.returnDate = returnDate
        self.passengers = passengers
        self.cabin = cabin
        self.maxStops = maxStops
        self.outboundWindow = outboundWindow
        self.returnWindow = returnWindow
        self.currency = currency
        self.language = language
        self.country = country
    }

    public var tripType: TripType { returnDate == nil ? .oneWay : .roundTrip }
}

// MARK: - Results

public struct FlightLeg: Hashable, Sendable, Codable {
    public var airlineCode: String
    public var flightNumber: String
    public var operatingAirlineCode: String?
    public var departureAirport: String
    public var departureAirportName: String?
    public var arrivalAirport: String
    public var arrivalAirportName: String?
    public var departure: LocalDateTime
    public var arrival: LocalDateTime
    public var durationMinutes: Int
    public var aircraft: String?
    public var legroom: String?
    public var overnight: Bool

    /// e.g. "UA 1234"
    public var displayFlightNumber: String { "\(airlineCode) \(flightNumber)" }
}

public struct Layover: Hashable, Sendable, Codable {
    public var airport: String
    public var airportName: String?
    public var city: String?
    public var durationMinutes: Int
    public var overnight: Bool
    /// Arrive at one airport, depart from another (e.g. LGA → JFK).
    public var changeOfAirport: Bool
}

public struct Flight: Hashable, Sendable, Codable, Identifiable {
    /// Stable id built from the flight numbers and dates.
    public var id: String
    /// Total trip price for the selected passengers. `nil` when Google didn't
    /// surface one (rare; mostly premium cabins).
    public var price: Double?
    public var currency: String
    public var durationMinutes: Int
    public var legs: [FlightLeg]
    public var layovers: [Layover]
    /// Google's "separate tickets" — connections not protected if you miss one.
    public var isSeparateTickets: Bool
    public var primaryAirlineCode: String?
    public var primaryAirlineName: String?
    /// True when Google put this row in its "Best" section.
    public var isGoogleBest: Bool
    /// Position in Google's own ordering (used for the "Best" sort).
    public var googleRank: Int

    public var stops: Int { max(legs.count - 1, 0) }
    public var departure: LocalDateTime? { legs.first?.departure }
    public var arrival: LocalDateTime? { legs.last?.arrival }
    public var origin: String? { legs.first?.departureAirport }
    public var destination: String? { legs.last?.arrivalAirport }
    /// Every marketing carrier on the itinerary.
    public var airlineCodes: [String] {
        var seen = Set<String>()
        return legs.map(\.airlineCode).filter { seen.insert($0).inserted }
    }
}

public struct SearchResults: Sendable, Hashable {
    /// Every flight, in Google's own order ("Best" first).
    public var flights: [Flight]
    /// The URL that was fetched (handy for debugging / "open in Google").
    public var pageURL: URL

    public var cheapestFirst: [Flight] {
        flights.sorted { a, b in
            switch (a.price, b.price) {
            case let (x?, y?): return x != y ? x < y : a.googleRank < b.googleRank
            case (nil, _?): return false
            case (_?, nil): return true
            default: return a.googleRank < b.googleRank
            }
        }
    }

    public var best: [Flight] { flights.sorted { $0.googleRank < $1.googleRank } }
}

// MARK: - Display helpers

extension LocalDate {
    /// Midnight UTC on this date — for formatting with a UTC formatter.
    public var utcStart: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    /// The date `days` later (or earlier, when negative).
    public func addingDays(_ days: Int) -> LocalDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(byAdding: .day, value: days, to: utcStart) ?? utcStart
        return LocalDate(date, timeZone: TimeZone(identifier: "UTC")!)
    }

    /// Whole days from this date to `other` (negative if earlier).
    public func days(until other: LocalDate) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.dateComponents([.day], from: utcStart, to: other.utcStart).day ?? 0
    }
}

extension Flight {
    /// +1 / +2 when the trip lands on a later calendar day than it leaves.
    public var arrivalDayOffset: Int {
        guard let dep = departure, let arr = arrival else { return 0 }
        return dep.date.days(until: arr.date)
    }
}
