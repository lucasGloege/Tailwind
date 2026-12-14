import XCTest
@testable import FlightKit

/// The search flow end to end, with Google's answers stubbed: what a bad
/// query, a rate limit, a server error or an empty page turns into, and that
/// the filters the app relies on are applied to real results.
final class SearchFlowTests: XCTestCase {
    private let jfkLhr = FlightQuery(origins: ["JFK"], destinations: ["LHR"], departureDate: LocalDate("2026-12-20")!)

    private static let throttledPage =
        "<script>AF_initDataCallback({key: 'ds:1', hash: '1', data:[\"ErrorResponse\"], sideChannel: {}});</script>"

    override func setUp() {
        super.setUp()
        StubProtocol.requested = []
        StubProtocol.status = 200
        StubProtocol.respond = { _ in "" }
    }

    override func tearDown() {
        StubProtocol.status = 200
        super.tearDown()
    }

    private func fixtureHTML() throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "search_page_jfk_lhr_nonstop_ds1", withExtension: "html", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func client() -> FlightSearchClient {
        FlightSearchClient(protocolClasses: [StubProtocol.self])
    }

    private func outboundError(_ query: FlightQuery) async -> Error? {
        do {
            _ = try await client().searchOutbound(query)
            return nil
        } catch {
            return error
        }
    }

    // MARK: bad queries never reach Google

    func testRejectsMissingAirports() async {
        var q = jfkLhr
        q.destinations = []
        let error = await outboundError(q) as? FlightSearchError
        guard case .invalidQuery = error else { return XCTFail("expected invalidQuery, got \(String(describing: error))") }
        XCTAssertTrue(StubProtocol.requested.isEmpty)
    }

    func testRejectsReturnBeforeDeparture() async {
        var q = jfkLhr
        q.returnDate = LocalDate("2026-12-19")
        let error = await outboundError(q) as? FlightSearchError
        XCTAssertEqual(error, .invalidQuery("Return date is before departure."))
        XCTAssertTrue(StubProtocol.requested.isEmpty)
    }

    func testRejectsTooManyPassengers() async {
        var q = jfkLhr
        q.passengers = Passengers(adults: 8, children: 2)
        let error = await outboundError(q) as? FlightSearchError
        XCTAssertEqual(error, .invalidQuery("Between 1 and 9 passengers."))
    }

    func testReturnsNeedAReturnDate() async throws {
        let html = try fixtureHTML()
        StubProtocol.respond = { _ in html }
        let outbound = try XCTUnwrap(try await client().searchOutbound(jfkLhr).flights.first)
        do {
            _ = try await client().searchReturns(jfkLhr, outbound: outbound)
            XCTFail("a one-way query has no returns")
        } catch let error as FlightSearchError {
            guard case .invalidQuery = error else { return XCTFail("got \(error)") }
        }
    }

    // MARK: Google's bad days

    func testRateLimitStatusIsThrottledAfterRetrying() async {
        StubProtocol.status = 429
        let error = await outboundError(jfkLhr) as? FlightSearchError
        XCTAssertEqual(error, .throttled)
        XCTAssertEqual(StubProtocol.requested.count, FlightSearchClient.attempts)
    }

    func testServerErrorIsRetriedThenReported() async {
        StubProtocol.status = 503
        let error = await outboundError(jfkLhr) as? FlightSearchError
        XCTAssertEqual(error, .http(status: 503))
        XCTAssertEqual(StubProtocol.requested.count, FlightSearchClient.attempts)
    }

    func testNotFoundIsNotRetried() async {
        StubProtocol.status = 404
        let error = await outboundError(jfkLhr) as? FlightSearchError
        XCTAssertEqual(error, .http(status: 404))
        XCTAssertEqual(StubProtocol.requested.count, 1)
    }

    func testRecoversWhenARetrySucceeds() async throws {
        let html = try fixtureHTML()
        var calls = 0
        StubProtocol.respond = { _ in
            calls += 1
            return calls == 1 ? Self.throttledPage : html
        }
        let results = try await client().searchOutbound(jfkLhr)
        XCTAssertEqual(results.flights.count, 20)
        XCTAssertEqual(StubProtocol.requested.count, 2)
    }

    func testPageWithoutResultsIsNoPayload() async {
        StubProtocol.respond = { _ in "<html><body>Before you continue to Google</body></html>" }
        let error = await outboundError(jfkLhr) as? FlightSearchError
        XCTAssertEqual(error, .noPayload)
    }

    func testErrorsReadAsSentences() {
        let all: [FlightSearchError] = [
            .invalidQuery("x"), .http(status: 500), .verificationRequired, .unsupportedClient,
            .throttled, .noPayload, .parseFailed(rawRows: 3),
        ]
        for error in all {
            let text = error.errorDescription ?? ""
            XCTAssertFalse(text.isEmpty, "\(error) has no message")
        }
        XCTAssertFalse(FlightSearchError.http(status: 500).errorDescription!.contains("HTTP"),
                       "people shouldn't see protocol jargon")
    }

    // MARK: filters on real results

    func testOutboundAppliesTheTimeWindow() async throws {
        let html = try fixtureHTML()
        StubProtocol.respond = { _ in html }
        var q = jfkLhr
        q.outboundWindow = TimeWindow(departAfter: 12 * 60)
        let results = try await client().searchOutbound(q)
        XCTAssertFalse(results.flights.isEmpty)
        XCTAssertLessThan(results.flights.count, 20, "the fixture has morning flights to drop")
        for f in results.flights {
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(f.legs.first).departure.minuteOfDay, 12 * 60)
        }
    }

    func testNonstopOnlyKeepsStopsOut() async throws {
        let html = try fixtureHTML()
        StubProtocol.respond = { _ in html }
        var q = jfkLhr
        q.maxStops = .nonstop
        let results = try await client().searchOutbound(q)
        XCTAssertFalse(results.flights.isEmpty)
        XCTAssertTrue(results.flights.allSatisfy { $0.stops == 0 })
    }

    func testCheapestFirstPutsPricedFlightsInOrder() async throws {
        let html = try fixtureHTML()
        StubProtocol.respond = { _ in html }
        let prices = try await client().searchOutbound(jfkLhr).cheapestFirst.compactMap(\.price)
        XCTAssertEqual(prices, prices.sorted())
    }
}
