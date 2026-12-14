import XCTest
@testable import FlightKit

/// Answers every request with whatever `respond` returns (and `status`),
/// and records the URLs.
final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var respond: (URL) -> String = { _ in "" }
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var requested: [URL] = []
    private static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        Self.lock.lock()
        Self.requested.append(url)
        let body = Self.respond(url)
        let status = Self.status
        Self.lock.unlock()
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class DateSearchTests: XCTestCase {
    private func fixtureHTML() throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "search_page_jfk_lhr_nonstop_ds1", withExtension: "html", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func flight(stops: Int) -> Flight {
        let legs = (0...stops).map { i in
            FlightLeg(
                airlineCode: "UA", flightNumber: "\(i)", operatingAirlineCode: nil,
                departureAirport: "SFO", departureAirportName: nil, arrivalAirport: "EWR", arrivalAirportName: nil,
                departure: LocalDateTime(date: LocalDate("2026-12-12")!, hour: 8, minute: 0),
                arrival: LocalDateTime(date: LocalDate("2026-12-12")!, hour: 16, minute: 0),
                durationMinutes: 300, aircraft: nil, legroom: nil, overnight: false
            )
        }
        return Flight(id: "x\(stops)", price: 1, currency: "USD", durationMinutes: 300, legs: legs, layovers: [],
                      isSeparateTickets: false, primaryAirlineCode: "UA", primaryAirlineName: nil,
                      isGoogleBest: false, googleRank: 0)
    }

    // MARK: stops

    func testMaxStopsAllows() {
        XCTAssertTrue(MaxStops.any.allows(flight(stops: 3)))
        XCTAssertTrue(MaxStops.nonstop.allows(flight(stops: 0)))
        XCTAssertFalse(MaxStops.nonstop.allows(flight(stops: 1)))
        XCTAssertTrue(MaxStops.oneOrFewer.allows(flight(stops: 1)))
        XCTAssertFalse(MaxStops.oneOrFewer.allows(flight(stops: 2)))
        XCTAssertEqual(MaxStops.nonstop.limit, 0)
        XCTAssertNil(MaxStops.any.limit)
    }

    // MARK: dates

    func testAddingDaysRollsOverMonthsAndYears() {
        XCTAssertEqual(LocalDate("2026-12-30")!.addingDays(3), LocalDate("2027-01-02"))
        XCTAssertEqual(LocalDate("2027-03-01")!.addingDays(-1), LocalDate("2027-02-28"))
        XCTAssertEqual(LocalDate("2028-02-28")!.addingDays(1), LocalDate("2028-02-29"))
    }

    func testNearbyDeparturesSkipThePastAndTheDayItself() {
        let q = FlightQuery(origins: ["SFO"], destinations: ["RDU"], departureDate: LocalDate("2026-12-20")!)
        let all = FlightSearchClient.nearbyDepartures(around: q, days: 2, today: LocalDate("2026-12-01")!)
        XCTAssertEqual(all.map(\.iso), ["2026-12-18", "2026-12-19", "2026-12-21", "2026-12-22"])
        let soon = FlightSearchClient.nearbyDepartures(around: q, days: 3, today: LocalDate("2026-12-19")!)
        XCTAssertEqual(soon.map(\.iso), ["2026-12-19", "2026-12-21", "2026-12-22", "2026-12-23"])
    }

    // MARK: sweep

    func testSweepPricesEachDateAndKeepsTheStay() async throws {
        let html = try fixtureHTML()
        StubProtocol.requested = []
        StubProtocol.respond = { _ in html }
        let expected = try XCTUnwrap(
            PageDecoder.flights(from: XCTUnwrap(PageDecoder.payload(in: html)), currency: "USD")
                .flights.compactMap(\.price).min())

        let client = FlightSearchClient(protocolClasses: [StubProtocol.self])
        let q = FlightQuery(origins: ["JFK"], destinations: ["LHR"],
                            departureDate: LocalDate("2026-12-20")!, returnDate: LocalDate("2026-12-27")!,
                            maxStops: .nonstop)
        let days = ["2026-12-19", "2026-12-20", "2026-12-21", "2026-12-20"].map { LocalDate($0)! }

        var prices: [DatePrice] = []
        for try await p in client.searchDates(q, departures: days) { prices.append(p) }

        XCTAssertEqual(StubProtocol.requested.count, 3, "duplicates are searched once")
        let sorted = prices.sorted { $0.departure < $1.departure }
        XCTAssertEqual(sorted.map(\.departure.iso), ["2026-12-19", "2026-12-20", "2026-12-21"])
        XCTAssertEqual(sorted.compactMap(\.returnDate).map(\.iso), ["2026-12-26", "2026-12-27", "2026-12-28"])
        XCTAssertEqual(sorted.compactMap(\.price), [expected, expected, expected])
    }

    func testSweepStopsWhenGoogleThrottles() async throws {
        StubProtocol.requested = []
        StubProtocol.respond = { _ in
            "<script>AF_initDataCallback({key: 'ds:1', hash: '1', data:[\"ErrorResponse\"], sideChannel: {}});</script>"
        }
        let client = FlightSearchClient(protocolClasses: [StubProtocol.self])
        let q = FlightQuery(origins: ["JFK"], destinations: ["LHR"], departureDate: LocalDate("2026-12-20")!)
        let days = (0..<10).map { LocalDate("2026-12-15")!.addingDays($0) }

        do {
            for try await _ in client.searchDates(q, departures: days, concurrency: 1) {}
            XCTFail("a throttled sweep should end with an error")
        } catch let error as FlightSearchError {
            XCTAssertEqual(error, .throttled)
        }
        // One date's three attempts, then the sweep gives up.
        XCTAssertEqual(StubProtocol.requested.count, FlightSearchClient.attempts)
    }

    func testSweepRefusesHugeRanges() async {
        let client = FlightSearchClient(protocolClasses: [StubProtocol.self])
        let q = FlightQuery(origins: ["JFK"], destinations: ["LHR"], departureDate: LocalDate("2026-12-20")!)
        let days = (0..<40).map { LocalDate("2026-12-01")!.addingDays($0) }
        do {
            for try await _ in client.searchDates(q, departures: days) {}
            XCTFail("expected a refusal")
        } catch {
            XCTAssertTrue(error is FlightSearchError)
        }
    }
}
