import Foundation

/// Pulls flight results out of a Google Flights search page.
///
/// The page inlines its results in `AF_initDataCallback({key: 'ds:1', …, data: [...], sideChannel: {}})`.
/// Elements `[2]` ("Best") and `[3]` ("Other") hold the flight rows. Row
/// positions follow `fli/search/_decoders.py`.
enum PageDecoder {
    private static let blobRegex = try! NSRegularExpression(
        pattern: #"AF_initDataCallback\((\{.*?\})\);"#,
        options: [.dotMatchesLineSeparators]
    )
    private static let keyRegex = try! NSRegularExpression(pattern: #"key:\s*'([^']+)'"#)
    private static let dataRegex = try! NSRegularExpression(
        pattern: #"data:(.*?), sideChannel"#,
        options: [.dotMatchesLineSeparators]
    )

    private static func firstGroup(_ regex: NSRegularExpression, in text: String) -> String? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound
        else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// The raw `ds:1` blob text, if present.
    static func ds1Blob(in html: String) -> String? {
        let ns = html as NSString
        for match in blobRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let blob = ns.substring(with: match.range(at: 1))
            if firstGroup(keyRegex, in: blob) == "ds:1" { return blob }
        }
        return nil
    }

    /// The decoded `ds:1` payload, or `nil` when the page didn't carry one.
    static func payload(in html: String) -> JSON? {
        guard let blob = ds1Blob(in: html), let data = firstGroup(dataRegex, in: blob) else { return nil }
        return JSON.parse(data)
    }

    /// Whether the page's `ds:1` is Google's throttling ErrorResponse.
    static func isErrorResponse(_ html: String) -> Bool {
        ds1Blob(in: html)?.contains("ErrorResponse") ?? false
    }

    /// Decodes every flight row. Returns the flights plus how many raw rows
    /// there were (so callers can tell "no flights" from "parser broke").
    static func flights(from payload: JSON, currency: String) -> (flights: [Flight], rawRows: Int) {
        var flights: [Flight] = []
        var raw = 0
        var rank = 0
        for (section, isBest) in [(2, true), (3, false)] {
            guard let rows = payload[section]?[0]?.array else { continue }
            for row in rows {
                raw += 1
                if let f = flight(from: row, isBest: isBest, rank: rank, currency: currency) {
                    flights.append(f)
                    rank += 1
                }
            }
        }
        return (flights, raw)
    }

    static func flight(from row: JSON, isBest: Bool, rank: Int, currency: String) -> Flight? {
        guard let detail = row[0], let rawLegs = detail[2]?.array else { return nil }

        // Price block: row[1] = [[..., price], token]. An empty head means
        // Google didn't pre-compute a price; a missing block is an ad row.
        guard let priceBlock = row[1], let head = priceBlock[0]?.array else { return nil }
        let price: Double?
        if head.isEmpty {
            price = nil
        } else {
            guard let p = head.last?.number else { return nil }
            price = p
        }

        let legs = rawLegs.compactMap(leg(from:))
        guard !legs.isEmpty, legs.count == rawLegs.count else { return nil }

        let duration = detail[9]?.int ?? legs.reduce(0) { $0 + $1.durationMinutes }
        let layovers = deriveLayovers(legs: legs, details: detail[13]?.array ?? [])
        let primaryCode = detail[0]?.string.flatMap { $0 == "multi" ? nil : $0 }
        let primaryName = detail[1]?[0]?.string

        let id = legs.map { "\($0.airlineCode)\($0.flightNumber)@\($0.departure.date.iso)" }.joined(separator: "-")

        return Flight(
            id: id,
            price: price,
            currency: currency,
            durationMinutes: duration,
            legs: legs,
            layovers: layovers,
            isSeparateTickets: detail[12]?.bool ?? false,
            primaryAirlineCode: primaryCode,
            primaryAirlineName: primaryName,
            isGoogleBest: isBest,
            googleRank: rank
        )
    }

    static func leg(from fl: JSON) -> FlightLeg? {
        guard
            let depAirport = fl[3]?.string,
            let arrAirport = fl[6]?.string,
            let dep = dateTime(date: fl[20], time: fl[8]),
            let arr = dateTime(date: fl[21], time: fl[10])
        else { return nil }

        let airlineInfo = fl[22]
        return FlightLeg(
            airlineCode: airlineInfo?[0]?.string ?? "",
            flightNumber: airlineInfo?[1]?.string ?? "",
            operatingAirlineCode: airlineInfo?[2]?.string,
            departureAirport: depAirport,
            departureAirportName: fl[4]?.string,
            arrivalAirport: arrAirport,
            arrivalAirportName: fl[5]?.string,
            departure: dep,
            arrival: arr,
            durationMinutes: fl[11]?.int ?? 0,
            aircraft: fl[17]?.string,
            legroom: fl[30]?.string ?? fl[14]?.string,
            overnight: fl[19]?.bool ?? false
        )
    }

    /// `[y, m, d]` + `[h, m]` (either may contain nulls, e.g. `[null, 30]` = 00:30).
    static func dateTime(date: JSON?, time: JSON?) -> LocalDateTime? {
        guard let d = date?.array, let t = time?.array else { return nil }
        guard d.contains(where: { !$0.isNull }), t.contains(where: { !$0.isNull }) else { return nil }
        func at(_ a: [JSON], _ i: Int) -> Int { i < a.count ? (a[i].int ?? 0) : 0 }
        return LocalDateTime(
            date: LocalDate(year: at(d, 0), month: at(d, 1), day: at(d, 2)),
            hour: at(t, 0),
            minute: at(t, 1)
        )
    }

    /// Layovers from consecutive legs; `details` (detail[13]) adds airport
    /// name and city: `[duration, IATA, IATA, null, airport_name, city, ...]`.
    static func deriveLayovers(legs: [FlightLeg], details: [JSON]) -> [Layover] {
        guard legs.count > 1 else { return [] }
        return (0..<(legs.count - 1)).map { i in
            let prev = legs[i], next = legs[i + 1]
            let minutes = max(Int(next.departure.utcDate.timeIntervalSince(prev.arrival.utcDate) / 60), 0)
            let entry = i < details.count ? details[i] : nil
            return Layover(
                airport: prev.arrivalAirport,
                airportName: entry?[4]?.string,
                city: entry?[5]?.string,
                durationMinutes: minutes,
                overnight: prev.arrival.date != next.departure.date,
                changeOfAirport: prev.arrivalAirport != next.departureAirport
            )
        }
    }
}
