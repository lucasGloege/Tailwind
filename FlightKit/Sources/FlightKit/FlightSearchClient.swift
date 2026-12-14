import Foundation

public enum FlightSearchError: LocalizedError, Sendable, Equatable {
    case invalidQuery(String)
    case http(status: Int)
    /// Google showed its "Verifying…" bot check on every attempt.
    case verificationRequired
    /// Google redirected to /travel/flights/unsupported.
    case unsupportedClient
    /// Google answered with its throttling ErrorResponse on every attempt.
    case throttled
    /// The page had no results payload (shape change or consent page).
    case noPayload
    /// Rows were present but none could be decoded — likely a format change.
    case parseFailed(rawRows: Int)
    /// The device has no internet connection.
    case offline
    /// The connection is up but Google didn't answer in time, or couldn't be reached.
    case unreachable

    public var errorDescription: String? {
        switch self {
        case let .invalidQuery(msg): return msg
        case let .http(status): return "Google Flights returned HTTP \(status)."
        case .verificationRequired: return "Google asked to verify this device. Try again in a minute."
        case .unsupportedClient: return "Google Flights rejected this client."
        case .throttled: return "Too many searches — Google is rate-limiting. Wait a few minutes or switch networks."
        case .noPayload: return "Google Flights didn't return results. The page format may have changed."
        case let .parseFailed(rows): return "Couldn't read \(rows) results — Google may have changed its format."
        case .offline: return "You're offline. Connect to the internet and try again."
        case .unreachable: return "Google Flights isn't answering. Check your connection and try again."
        }
    }

    /// Network failures in plain words: `.offline` when there's no
    /// connection, `.unreachable` when Google can't be reached. Anything
    /// else (a cancel included) comes back as `nil` and is thrown as is.
    init?(_ error: URLError) {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            self = .offline
        case .timedOut, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
             .secureConnectionFailed:
            self = .unreachable
        default:
            return nil
        }
    }
}

/// Talks to Google Flights directly from the device. Port of fli's
/// search-page transport (`fli/search/_tfs.py`, `fli/search/flights.py`).
public actor FlightSearchClient {
    /// Pre-accepted consent cookie; skips the EU consent interstitial.
    static let socsCookie = "CAISNQgQEitib3FfaWRlbnRpdHlmcm9udGVuZHVpc2VydmVyXzIwMjQwMzE3LjA5X3AwGgJlbiADGgYIgLC_rwY"

    /// Desktop Safari. Matches the TLS fingerprint URLSession presents and
    /// gets the same desktop page fli parses.
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    static let attempts = 3
    static let backoff: [Double] = [0.5, 1.5]

    private var session: URLSession
    /// Extra URL protocols, so tests can answer requests without the network.
    private let protocolClasses: [AnyClass]

    public init() {
        protocolClasses = []
        session = Self.makeSession(protocolClasses: [])
    }

    /// For tests: requests go through these URL protocols first.
    init(protocolClasses: [AnyClass]) {
        self.protocolClasses = protocolClasses
        session = Self.makeSession(protocolClasses: protocolClasses)
    }

    private static func makeSession(protocolClasses: [AnyClass]) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        if !protocolClasses.isEmpty {
            config.protocolClasses = protocolClasses + (config.protocolClasses ?? [])
        }
        config.timeoutIntervalForRequest = 30
        // The request timeout only covers gaps between bytes, so a page that
        // trickles in could hang a search for many minutes. Cap the whole load.
        config.timeoutIntervalForResource = 60
        config.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "en-US,en;q=0.9",
        ]
        // Ephemeral sessions get their own in-memory cookie jar.
        if let cookie = HTTPCookie(properties: [
            .domain: ".google.com", .path: "/", .name: "SOCS", .value: socsCookie, .secure: "TRUE",
        ]) {
            config.httpCookieStorage?.setCookie(cookie)
        }
        config.httpCookieAcceptPolicy = .always
        return URLSession(configuration: config)
    }

    /// Drops Google's session cookies (keeps consent). Clears a sticky bot check.
    private func resetCookies() {
        session.invalidateAndCancel()
        session = Self.makeSession(protocolClasses: protocolClasses)
    }

    // MARK: - Public API

    /// Outbound options (or the whole one-way board), in Google's order.
    /// The query's outbound time window is applied.
    public func searchOutbound(_ query: FlightQuery) async throws -> SearchResults {
        try validate(query)
        let url = TFS.pageURL(tfs: TFS.searchToken(for: query), query: query)
        var results = try await fetchResults(url: url, currency: query.currency)
        if !query.outboundWindow.isEmpty {
            results.flights = results.flights.filter(query.outboundWindow.allows)
        }
        results.flights = results.flights.filter(query.maxStops.allows)
        return results
    }

    /// Return options for a chosen outbound. Prices are the round-trip total.
    public func searchReturns(_ query: FlightQuery, outbound: Flight) async throws -> SearchResults {
        try validate(query)
        guard query.returnDate != nil else { throw FlightSearchError.invalidQuery("No return date set.") }
        let url = TFS.pageURL(tfs: TFS.searchToken(for: query, pinnedOutbound: outbound), query: query)
        var results = try await fetchResults(url: url, currency: query.currency)
        if !query.returnWindow.isEmpty {
            results.flights = results.flights.filter(query.returnWindow.allows)
        }
        results.flights = results.flights.filter(query.maxStops.allows)
        return results
    }

    /// Outbound flights that use a *nearby* airport at either end (e.g. OAK
    /// instead of SJC, EWR instead of JFK). Runs one extra multi-airport
    /// search and keeps only rows that differ from the exact airports.
    /// Returns `nil` when there are no nearby airports to try.
    ///
    /// For round trips, prices assume returning between the same pair, so
    /// they can shift slightly once the return is picked.
    public func searchNearby(_ query: FlightQuery, radiusKm: Double = 120, perSide: Int = 3) async throws -> SearchResults? {
        let extraOrigins = query.origins.flatMap { Directory.nearbyAirports(to: $0, radiusKm: radiusKm, limit: perSide).map(\.code) }
        let extraDestinations = query.destinations.flatMap { Directory.nearbyAirports(to: $0, radiusKm: radiusKm, limit: perSide).map(\.code) }
        guard !extraOrigins.isEmpty || !extraDestinations.isEmpty else { return nil }

        var wide = query
        wide.origins = unique(query.origins + extraOrigins)
        wide.destinations = unique(query.destinations + extraDestinations)

        var results = try await searchOutbound(wide)
        let exactOrigins = Set(query.origins), exactDestinations = Set(query.destinations)
        results.flights = results.flights.filter { f in
            guard let o = f.origin, let d = f.destination else { return false }
            return !(exactOrigins.contains(o) && exactDestinations.contains(d))
        }
        return results
    }

    private nonisolated func unique(_ codes: [String]) -> [String] {
        var seen = Set<String>()
        return codes.filter { seen.insert($0).inserted }
    }

    /// Opens the chosen itinerary on Google Flights (fares + booking options).
    public nonisolated func bookingURL(for itinerary: [Flight], query: FlightQuery) -> URL {
        let segments = itinerary.map { $0.legs.map(TFS.PinnedLeg.init) }
        guard let tfs = TFS.bookingToken(
            segments: segments,
            passengers: query.passengers.codes,
            cabin: query.cabin.rawValue
        ) else {
            return URL(string: TFS.pageBase)!
        }
        return URL(string: "\(TFS.pageBase)/booking?tfs=\(tfs)&hl=\(query.language)&gl=\(query.country)&curr=\(query.currency)")!
    }

    /// The Google Flights web page for this search (for "open in browser").
    public nonisolated func searchPageURL(for query: FlightQuery) -> URL {
        TFS.pageURL(tfs: TFS.searchToken(for: query), query: query)
    }

    /// Raw page HTML, for debugging when Google changes things.
    public func fetchHTML(for query: FlightQuery) async throws -> String {
        let (html, _) = try await get(searchPageURL(for: query))
        return html
    }

    // MARK: - Internals

    func validate(_ query: FlightQuery) throws {
        guard !query.origins.isEmpty, !query.destinations.isEmpty else {
            throw FlightSearchError.invalidQuery("Pick where you're flying from and to.")
        }
        if let r = query.returnDate, r < query.departureDate {
            throw FlightSearchError.invalidQuery("Return date is before departure.")
        }
        guard (1...9).contains(query.passengers.total) else {
            throw FlightSearchError.invalidQuery("Between 1 and 9 passengers.")
        }
    }

    private func get(_ url: URL) async throws -> (String, URL?) {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch let error as URLError {
            throw FlightSearchError(error) ?? error
        }
        let http = response as? HTTPURLResponse
        if let status = http?.statusCode, !(200..<300).contains(status) {
            throw FlightSearchError.http(status: status)
        }
        return (String(decoding: data, as: UTF8.self), response.url)
    }

    func fetchResults(url: URL, currency: String) async throws -> SearchResults {
        var reasons: [FlightSearchError] = []
        for attempt in 0..<Self.attempts {
            let (html, finalURL) = try await get(url)
            let path = finalURL?.path ?? ""

            if path.contains("/travel/flights/unsupported") {
                throw FlightSearchError.unsupportedClient
            }

            if PageDecoder.isErrorResponse(html) {
                reasons.append(.throttled)
            } else if let payload = PageDecoder.payload(in: html) {
                let decoded = PageDecoder.flights(from: payload, currency: currency)
                if decoded.rawRows > 0 && decoded.flights.isEmpty {
                    throw FlightSearchError.parseFailed(rawRows: decoded.rawRows)
                }
                return SearchResults(flights: decoded.flights, pageURL: url)
            } else if path.contains("/sgsync") {
                reasons.append(.verificationRequired)
                resetCookies()
            } else {
                reasons.append(.noPayload)
            }

            if attempt + 1 < Self.attempts {
                let delay = Self.backoff[min(attempt, Self.backoff.count - 1)]
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
        if let last = reasons.last, reasons.allSatisfy({ $0 == last }) { throw last }
        throw FlightSearchError.noPayload
    }
}
