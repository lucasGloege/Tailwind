import FlightKit
import Foundation
import Observation

@Observable
final class SearchModel {
    /// One airport or several searched together (home, a whole city).
    var from: AirportChoice?
    var to: AirportChoice?
    var isRoundTrip = true
    var departDate = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
    var returnDate = Calendar.current.date(byAdding: .day, value: 21, to: .now) ?? .now
    var outboundWindow = TimeWindow()
    var returnWindow = TimeWindow()
    /// Also look for cheaper flights from/to nearby airports.
    var includeNearby = true
    /// Only show flights with no stops.
    var nonstopOnly = false
    var passengers = Passengers()
    var cabin: CabinClass = .economy
    /// The ticket asks for dates only after a destination, and shows Search
    /// only once they're chosen.
    var departPicked = false
    var returnPicked = false

    var origin: Airport? { from?.main }
    var destination: Airport? { to?.main }

    var datesReady: Bool { departPicked && (!isRoundTrip || returnPicked) }

    var canSearch: Bool { query != nil }

    var query: FlightQuery? {
        guard let from, let to, Set(from.codes).isDisjoint(with: to.codes) else { return nil }
        return FlightQuery(
            origins: from.codes,
            destinations: to.codes,
            departureDate: LocalDate(departDate),
            returnDate: isRoundTrip ? LocalDate(returnDate) : nil,
            passengers: passengers,
            cabin: cabin,
            maxStops: nonstopOnly ? .nonstop : .any,
            outboundWindow: outboundWindow,
            returnWindow: isRoundTrip ? returnWindow : TimeWindow()
        )
    }

    /// Results moved to another day: show its dates on the ticket.
    func showDates(of query: FlightQuery) {
        if let ret = query.returnDate { returnDate = ret.localNoon }
        departDate = query.departureDate.localNoon
        departPicked = true
        returnPicked = query.returnDate != nil || returnPicked
    }

    func swap() {
        (from, to) = (to, from)
    }

    /// Keeps the return on or after departure.
    func departDateChanged() {
        if returnDate < departDate {
            returnDate = Calendar.current.date(byAdding: .day, value: 7, to: departDate) ?? departDate
        }
    }

    /// Back to the first question, keeping where you fly from.
    func startOver() {
        to = nil
        departPicked = false
        returnPicked = false
    }
}
