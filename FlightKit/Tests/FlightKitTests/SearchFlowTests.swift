import XCTest
@testable import FlightKit

/// Answers requests from a script of replies, one per request, so a test can
/// play out a search: a throttled page then a good one, a dropped
/// connection, an error status, Google's "unsupported" redirect.
final class ScriptedProtocol: URLProtocol {
    enum Reply {
        case page(String)
        case status(Int)
        case fail(URLError.Code)
        /// Answer as if Google redirected to this path.
        case redirected(path: String)
    }

    nonisolated(unsafe) static var script: [Reply] = []
    nonisolated(unsafe) static var requests = 0
    private static let lock = NSLock()

    static func play(_ replies: [Reply]) {
        lock.lock()
        script = replies
        requests = 0
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests += 1
        // The last reply repeats once the script runs out.
        let reply = Self.script.count > 1 ? Self.script.removeFirst() : Self.script.first ?? .page("")
        Self.lock.unlock()

        let url = request.url!
        switch reply {
        case let .fail(code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        case let .status(code):
            send(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!, body: "")
        case let .page(html):
            send(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body: html)
        case let .redirected(path):
            let moved = URL(string: "https://www.google.com\(path)")!
            send(HTTPURLResponse(url: moved, statusCode: 200, httpVersion: nil, headerFields: nil)!, body: "")
        }
    }

    private func send(_ response: HTTPURLResponse, body: String) {
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// The search flow the Results screen runs: what comes back, and how each
/// way it can go wrong reaches the app.
final class SearchFlowTests: XCTestCase {
    private let throttledPage =
        "<script>AF_initDataCallback({key: 'ds:1', hash: '1', data:[\"ErrorResponse\"], sideChannel: {}});</script>"

    private var query: FlightQuery {
        FlightQuery(origins: ["JFK"], destinations: ["LHR"], departureDate: LocalDate("2026-10-25")!)
    }

    private func fixtureHTML() throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "search_page_jfk_lhr_nonstop_ds1", withExtension: "html", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func client() -> FlightSearchClient {
        FlightSearchClient(protocolClasses: [ScriptedProtocol.self])
    }

    // MARK: results

    func testOutboundSearchReturnsThePage() async throws {
        ScriptedProtocol.play([.page(try fixtureHTML())])
        let results = try await client().searchOutbound(query)
        XCTAssertEqual(results.flights.count, 20)
        XCTAssertEqual(results.cheapestFirst.first?.price, results.flights.compactMap(\.price).min())
        XCTAssertEqual(ScriptedProtocol.requests, 1)
    }

    func testOutboundSearchKeepsOnlyFlightsInTheTimeWindow() async throws {
        let html = try fixtureHTML()
        ScriptedProtocol.play([.page(html)])
        var q = query
        q.outboundWindow = TimeWindow(departAfter: 17 * 60)

        let results = try await client().searchOutbound(q)

        let all = PageDecoder.flights(from: try XCTUnwrap(PageDecoder.payload(in: html)), currency: "USD").flights
        let evening = all.filter { ($0.legs.first?.departure.minuteOfDay ?? 0) >= 17 * 60 }
        XCTAssertEqual(results.flights.map(\.id), evening.map(\.id))
        XCTAssertLessThan(results.flights.count, all.count, "the fixture should have flights on both sides of 5 PM")
    }

    // MARK: retries

    func testThrottledPageIsRetriedUntilResultsArrive() async throws {
        ScriptedProtocol.play([.page(throttledPage), .page(try fixtureHTML())])
        let results = try await client().searchOutbound(query)
        XCTAssertEqual(results.flights.count, 20)
        XCTAssertEqual(ScriptedProtocol.requests, 2)
    }

    func testThrottledOnEveryAttemptSaysSo() async throws {
        ScriptedProtocol.play([.page(throttledPage)])
        await assertSearch(throws: .throttled)
        XCTAssertEqual(ScriptedProtocol.requests, FlightSearchClient.attempts)
    }

    // MARK: failures the app shows

    func testNoConnectionIsOffline() async {
        ScriptedProtocol.play([.fail(.notConnectedToInternet)])
        await assertSearch(throws: .offline)
    }

    func testTimeoutIsUnreachable() async {
        ScriptedProtocol.play([.fail(.timedOut)])
        await assertSearch(throws: .unreachable)
    }

    func testCancelStaysACancel() async {
        // The Results screen treats a cancel as "went away", never as an error.
        ScriptedProtocol.play([.fail(.cancelled)])
        do {
            _ = try await client().searchOutbound(query)
            XCTFail("expected a cancel")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cancelled)
        } catch {
            XCTFail("expected URLError.cancelled, got \(error)")
        }
    }

    func testErrorStatusIsReported() async {
        ScriptedProtocol.play([.status(503)])
        await assertSearch(throws: .http(status: 503))
    }

    func testUnsupportedRedirectIsReported() async {
        ScriptedProtocol.play([.redirected(path: "/travel/flights/unsupported")])
        await assertSearch(throws: .unsupportedClient)
        XCTAssertEqual(ScriptedProtocol.requests, 1, "an unsupported client isn't retried")
    }

    func testOfflineEndsADateSweepAtOnce() async throws {
        ScriptedProtocol.play([.fail(.notConnectedToInternet)])
        let days = (0..<6).map { LocalDate("2026-12-15")!.addingDays($0) }
        do {
            for try await _ in client().searchDates(query, departures: days, concurrency: 1) {}
            XCTFail("an offline sweep should end with an error")
        } catch let error as FlightSearchError {
            XCTAssertEqual(error, .offline)
        }
        XCTAssertEqual(ScriptedProtocol.requests, 1)
    }

    // MARK: bad queries never reach the network

    func testInvalidQueriesAreRefusedBeforeSearching() async {
        ScriptedProtocol.play([.page("")])
        var noDestination = query
        noDestination.destinations = []
        var backwards = query
        backwards.returnDate = query.departureDate.addingDays(-1)
        var crowd = query
        crowd.passengers = Passengers(adults: 10)

        for q in [noDestination, backwards, crowd] {
            do {
                _ = try await client().searchOutbound(q)
                XCTFail("expected \(q) to be refused")
            } catch let error as FlightSearchError {
                guard case .invalidQuery = error else { return XCTFail("expected invalidQuery, got \(error)") }
            } catch {
                XCTFail("expected FlightSearchError, got \(error)")
            }
        }
        XCTAssertEqual(ScriptedProtocol.requests, 0)
    }

    func testReturnsNeedAReturnDate() async throws {
        ScriptedProtocol.play([.page(try fixtureHTML())])
        let outbound = try await client().searchOutbound(query).flights[0]
        do {
            _ = try await client().searchReturns(query, outbound: outbound)
            XCTFail("a one-way query has no returns")
        } catch let error as FlightSearchError {
            guard case .invalidQuery = error else { return XCTFail("expected invalidQuery, got \(error)") }
        }
    }

    // MARK: helpers

    private func assertSearch(throws expected: FlightSearchError,
                              file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await client().searchOutbound(query)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as FlightSearchError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("expected \(expected), got \(error)", file: file, line: line)
        }
    }
}
