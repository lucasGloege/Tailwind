import FlightKit
import Foundation

// Command-line test harness for FlightKit. Run from the FlightKit folder:
//
//   swift run tailwind-cli SJC JFK 2026-12-12              (one-way)
//   swift run tailwind-cli SJC JFK 2026-12-12 2026-12-15   (round trip)
//   swift run tailwind-cli SJC JFK 2026-12-12 --html page.html   (save raw page)
//
// Compare against Python fli:  fli flights SJC JFK 2026-12-12

func usage() -> Never {
    print("usage: tailwind-cli FROM TO YYYY-MM-DD [RETURN-DATE] [--html FILE]")
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
var htmlPath: String?
if let i = args.firstIndex(of: "--html"), i + 1 < args.count {
    htmlPath = args[i + 1]
    args.removeSubrange(i...(i + 1))
}
guard args.count >= 3, let depart = LocalDate(args[2]) else { usage() }
let returnDate = args.count >= 4 ? LocalDate(args[3]) : nil

let query = FlightQuery(
    origins: args[0].split(separator: ",").map(String.init),
    destinations: args[1].split(separator: ",").map(String.init),
    departureDate: depart,
    returnDate: returnDate
)

func time(_ t: LocalDateTime?) -> String {
    guard let t else { return "--:--" }
    return String(format: "%02d:%02d", t.hour, t.minute)
}

func duration(_ minutes: Int) -> String { "\(minutes / 60)h \(minutes % 60)m" }

func describe(_ f: Flight) -> String {
    let price = f.price.map { String(format: "$%.0f", $0) } ?? "—"
    let flights = f.legs.map(\.displayFlightNumber).joined(separator: ", ")
    let stops = f.stops == 0 ? "nonstop" : "\(f.stops) stop" + (f.stops > 1 ? "s" : "") + " (" + f.layovers.map(\.airport).joined(separator: ", ") + ")"
    let aircraft = Set(f.legs.compactMap(\.aircraft)).sorted().joined(separator: " / ")
    let flags = (f.isGoogleBest ? " ★best" : "") + (f.isSeparateTickets ? " ⚠︎separate tickets" : "")
    return "\(price.padding(toLength: 7, withPad: " ", startingAt: 0)) \(time(f.departure))→\(time(f.arrival))  \(duration(f.durationMinutes).padding(toLength: 8, withPad: " ", startingAt: 0)) \(stops)  \(flights)  [\(aircraft)]\(flags)"
}

let client = FlightSearchClient()
print("Google Flights page: \(client.searchPageURL(for: query))\n")

do {
    if let htmlPath {
        let html = try await client.fetchHTML(for: query)
        try html.write(toFile: htmlPath, atomically: true, encoding: .utf8)
        print("Saved \(html.count) characters to \(htmlPath)")
        exit(0)
    }

    let start = Date()
    let outbound = try await client.searchOutbound(query)
    print("Outbound — \(outbound.flights.count) flights in \(String(format: "%.1f", Date().timeIntervalSince(start)))s, cheapest first:")
    for f in outbound.cheapestFirst.prefix(15) { print("  " + describe(f)) }

    if query.tripType == .roundTrip, let pick = outbound.cheapestFirst.first {
        print("\nReturns for cheapest outbound (\(pick.legs.map(\.displayFlightNumber).joined(separator: ", "))) — round-trip totals:")
        let returns = try await client.searchReturns(query, outbound: pick)
        for f in returns.cheapestFirst.prefix(15) { print("  " + describe(f)) }
        if let ret = returns.cheapestFirst.first {
            print("\nBook: \(client.bookingURL(for: [pick, ret], query: query))")
        }
    } else if let pick = outbound.cheapestFirst.first {
        print("\nBook: \(client.bookingURL(for: [pick], query: query))")
    }
} catch {
    print("Error: \(error.localizedDescription)")
    exit(1)
}
