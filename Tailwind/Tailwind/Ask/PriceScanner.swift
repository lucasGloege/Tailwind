import FlightKit
import Foundation

/// A trip Ask Tailwind found: real flights from a real search.
struct TripOption: Identifiable, Hashable {
    let id = UUID()
    var query: FlightQuery
    /// Outbound only (one-way) or outbound + return.
    var flights: [Flight]
    var total: Double?
    var currency: String

    var outbound: Flight? { flights.first }
    var returnFlight: Flight? { flights.count > 1 ? flights.last : nil }
}

/// What a month of fares looks like, for ballpark answers.
struct Ballpark: Hashable {
    var low: Double
    var median: Double
    var high: Double
    var cheapestDeparture: LocalDate
    var cheapestReturn: LocalDate?
    var nonstopLow: Double?
    var connectingLow: Double?
    /// Cheapest fare per airline, cheapest first.
    var airlines: [(code: String, price: Double)]
    var datesChecked: Int
    var currency: String
    var checkedAt: Date

    static func == (a: Ballpark, b: Ballpark) -> Bool {
        a.low == b.low && a.high == b.high && a.cheapestDeparture == b.cheapestDeparture && a.checkedAt == b.checkedAt
    }

    func hash(into h: inout Hasher) {
        h.combine(low); h.combine(high); h.combine(checkedAt)
    }
}

/// One date pair to price.
struct DatePair: Hashable {
    var depart: LocalDate
    var back: LocalDate?
    var outboundWindow = TimeWindow()
    var returnWindow = TimeWindow()
    var note: String?
}

/// Works out which dates to search and runs the searches, gently.
enum PriceScanner {
    /// Most date pairs one question may search (each is a full Google search).
    static let maxPairs = 8

    struct Request {
        var origins: [String]
        var destinations: [String]
        var earliest: LocalDate
        var latest: LocalDate
        var nights: ClosedRange<Int>?
        var passengers: Passengers
        var cabin: CabinClass
        var nonstopOnly: Bool
        var departAfterMinute: Int?
        /// Land by this time on the day you leave ("before 5 pm").
        var arriveBeforeMinute: Int?
        /// The flight home leaves before this time ("the morning").
        var returnBeforeMinute: Int?
        /// The flight home leaves after this time ("in the evening").
        var returnAfterMinute: Int?
        var arriveBy: LocalDate?
        /// Days a departure may fall on (1 = Sunday … 7 = Saturday), for weekends.
        var departWeekdays: Set<Int>?
        var busy: [BusyBlock]
        var holidays: [Holiday]
        var limit: Int
    }

    // MARK: Picking dates

    static func datePairs(for r: Request) -> [DatePair] {
        let span = max(0, r.earliest.days(until: r.latest))
        var departures = (0...span).map { r.earliest.adding(days: $0) }
        if let arriveBy = r.arriveBy {
            departures = departures.filter { $0.days(until: arriveBy) >= 1 }
        }
        if let days = r.departWeekdays {
            departures = departures.filter { days.contains($0.weekday) }
        }
        guard !departures.isEmpty else { return [] }

        let nightsList: [Int?] = r.nights.map { range in Array(range).map { Optional($0) } } ?? [nil]
        var all: [(pair: DatePair, score: Double)] = []
        let holidayDays = Set(r.holidays.map(\.date))
        for d in departures {
            for n in nightsList {
                let back = n.map { d.adding(days: $0) }
                guard var pair = fit(DatePair(depart: d, back: back), r) else { continue }
                var score = 0.0
                let short = (n ?? 7) <= 4
                if short, [6, 7].contains(d.weekday) { score += 2 }    // Fri/Sat out for short trips
                if let b = back, short, [1, 2].contains(b.weekday) { score += 1 }  // back Sun/Mon
                if let b = back {
                    let tripDays = (0...max(0, d.days(until: b))).map { d.adding(days: $0) }
                    if let h = r.holidays.first(where: { tripDays.contains($0.date) }) {
                        score += 3
                        pair.note = h.name
                    }
                } else if holidayDays.contains(d) {
                    score += 1
                }
                all.append((pair, score))
            }
        }
        guard !all.isEmpty else { return [] }

        // Spread picks across the window: best-scored pair per evenly spaced slot.
        let byDeparture = Dictionary(grouping: all, by: { $0.pair.depart })
        let days = byDeparture.keys.sorted()
        let slots = min(r.limit, days.count)
        var picks: [DatePair] = []
        for i in 0..<slots {
            let day = days[Int((Double(i) + 0.5) * Double(days.count) / Double(slots))]
            if let best = byDeparture[day]?.max(by: { $0.score < $1.score }) {
                picks.append(best.pair)
            }
        }
        // Holiday trips are worth checking even if the spread skipped them.
        for extra in all.filter({ $0.pair.note != nil }).sorted(by: { $0.score > $1.score })
            where picks.count < r.limit && !picks.contains(where: { $0.depart == extra.pair.depart }) {
            picks.append(extra.pair)
        }
        return picks.sorted { $0.depart < $1.depart }
    }

    /// Applies your schedule: leave after work, don't fly through busy days,
    /// get back before the next thing. Returns nil when the pair can't work.
    private static func fit(_ pair: DatePair, _ r: Request) -> DatePair? {
        var p = pair
        var departAfter = r.departAfterMinute
        let cal = Calendar.current
        for block in r.busy {
            let startDay = LocalDate(block.start), endDay = LocalDate(block.end.addingTimeInterval(-1))
            // Busy on the departure day: leave 90 minutes after it ends.
            if startDay <= p.depart && p.depart <= endDay {
                if block.isAllDay { return nil }
                if LocalDate(block.end) == p.depart {
                    let comps = cal.dateComponents([.hour, .minute], from: block.end)
                    let minute = (comps.hour ?? 0) * 60 + (comps.minute ?? 0) + 90
                    departAfter = max(departAfter ?? 0, minute)
                } else {
                    return nil
                }
            }
            // Busy on the return day: land at least 90 minutes before it starts.
            if let back = p.back, startDay == back, !block.isAllDay {
                let comps = cal.dateComponents([.hour, .minute], from: block.start)
                let minute = (comps.hour ?? 0) * 60 + (comps.minute ?? 0) - 90
                if minute < 6 * 60 { return nil }
                p.returnWindow.arriveBefore = min(p.returnWindow.arriveBefore ?? 24 * 60, minute)
            }
            // Busy in between (you'd be away): skip the pair.
            if let back = p.back, p.depart < startDay, endDay < back { return nil }
        }
        if let after = departAfter {
            if after > 22 * 60 { return nil }
            p.outboundWindow.departAfter = after
        }
        if let by = r.arriveBeforeMinute {
            p.outboundWindow.arriveBefore = min(p.outboundWindow.arriveBefore ?? by, by)
        }
        if let before = r.returnBeforeMinute, p.back != nil {
            p.returnWindow.departBefore = min(p.returnWindow.departBefore ?? before, before)
        }
        if let after = r.returnAfterMinute, p.back != nil {
            p.returnWindow.departAfter = max(p.returnWindow.departAfter ?? after, after)
        }
        return p
    }

    // MARK: Searching

    struct PairResult {
        var pair: DatePair
        var query: FlightQuery
        var flights: [Flight]
        /// Flights Google returned before the times asked for were applied.
        var found: Int
    }

    /// Searches each pair (three at a time) and reports progress.
    static func search(_ r: Request, pairs: [DatePair], progress: @escaping (Int, Int) -> Void) async -> [PairResult] {
        var results: [PairResult] = []
        var done = 0
        progress(0, pairs.count)
        await withTaskGroup(of: PairResult?.self) { group in
            var iterator = pairs.makeIterator()
            func addNext() {
                guard let pair = iterator.next() else { return }
                let query = FlightQuery(
                    origins: r.origins,
                    destinations: r.destinations,
                    departureDate: pair.depart,
                    returnDate: pair.back,
                    passengers: r.passengers,
                    cabin: r.cabin,
                    maxStops: r.nonstopOnly ? .nonstop : .any,
                    outboundWindow: pair.outboundWindow,
                    returnWindow: pair.returnWindow
                )
                // Runs on the main actor; the search itself happens inside the
                    // FlightSearchClient actor, so three still run at once.
                group.addTask { @MainActor in
                    // Searched without the time window, so "nothing at those
                    // times" can be told apart from "no flights at all".
                    var open = query
                    open.outboundWindow = TimeWindow()
                    guard let found = try? await flightClient.searchOutbound(open) else { return nil }
                    // "Land by 5 pm" means that day, not 9 am the next morning.
                    let sameDay = r.arriveBeforeMinute != nil
                    let flights = found.cheapestFirst.filter {
                        pair.outboundWindow.allows($0) && $0.price != nil && (!sameDay || $0.arrivalDayOffset == 0)
                    }
                    return PairResult(pair: pair, query: query, flights: flights, found: found.flights.count)
                }
            }
            for _ in 0..<3 { addNext() }
            for await result in group {
                done += 1
                progress(done, pairs.count)
                if let result { results.append(result) }
                addNext()
            }
        }
        return results.sorted { $0.pair.depart < $1.pair.depart }
    }

    /// The best few complete trips, cheapest first. For round trips this
    /// picks a return for each (one more search per option).
    static func options(from results: [PairResult], preference: AirlinePreference, count: Int = 3) async -> [TripOption] {
        // Cheapest flight per date pair, ranked with your airline preference.
        // With fewer pairs than options (fixed dates), the next cheapest
        // flights on the same dates fill the rest.
        let ranked: [(PairResult, [Flight])] = results.map { r in (r, r.flights.rankedCheapest(with: preference).map(\.flight)) }
        var candidates: [(PairResult, Flight)] = []
        for depth in 0..<5 where candidates.count < count {
            let layer = ranked.compactMap { entry -> (PairResult, Flight)? in depth < entry.1.count ? (entry.0, entry.1[depth]) : nil }
                .sorted { ($0.1.price ?? .infinity) < ($1.1.price ?? .infinity) }
            candidates += layer.prefix(count - candidates.count)
        }

        var options: [TripOption] = []
        for (result, outbound) in candidates {
            if result.query.returnDate == nil {
                options.append(TripOption(query: result.query, flights: [outbound], total: outbound.price, currency: outbound.currency))
                continue
            }
            guard let returns = try? await flightClient.searchReturns(result.query, outbound: outbound),
                  let back = returns.flights.rankedCheapest(with: preference)
                    .map(\.flight)
                    .first(where: { result.pair.returnWindow.allows($0) && $0.price != nil })
            else { continue }
            options.append(TripOption(query: result.query, flights: [outbound, back], total: back.price, currency: back.currency))
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return options.sorted { ($0.total ?? .infinity) < ($1.total ?? .infinity) }
    }

    static func ballpark(from results: [PairResult], currency: String) -> Ballpark? {
        let cheapest = results.compactMap { r in r.flights.first?.price.map { (r.pair, $0) } }
        guard let low = cheapest.min(by: { $0.1 < $1.1 }) else { return nil }
        let prices = cheapest.map(\.1).sorted()
        let all = results.flatMap(\.flights)
        let nonstop = all.filter { $0.stops == 0 }.compactMap(\.price).min()
        let connecting = all.filter { $0.stops > 0 }.compactMap(\.price).min()
        var perAirline: [String: Double] = [:]
        for f in all {
            guard let price = f.price, let code = f.primaryAirlineCode ?? f.legs.first?.airlineCode else { continue }
            perAirline[code] = min(perAirline[code] ?? .infinity, price)
        }
        return Ballpark(
            low: low.1,
            median: prices[prices.count / 2],
            high: prices.last ?? low.1,
            cheapestDeparture: low.0.depart,
            cheapestReturn: low.0.back,
            nonstopLow: nonstop,
            connectingLow: connecting,
            airlines: perAirline.sorted { $0.value < $1.value }.prefix(3).map { (code: $0.key, price: $0.value) },
            datesChecked: cheapest.count,
            currency: currency,
            checkedAt: Date()
        )
    }
}
