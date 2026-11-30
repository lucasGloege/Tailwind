import FlightKit
import Foundation
import Observation

@Observable
final class SearchModel {
    var origin: Airport?
    var destination: Airport?
    var isRoundTrip = true
    var departDate = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
    var returnDate = Calendar.current.date(byAdding: .day, value: 21, to: .now) ?? .now
    var outboundWindow = TimeWindow()
    var returnWindow = TimeWindow()
    /// Also look for cheaper flights from/to nearby airports.
    var includeNearby = true
    var passengers = Passengers()
    var cabin: CabinClass = .economy

    var canSearch: Bool { query != nil }

    var query: FlightQuery? {
        guard let origin, let destination, origin.code != destination.code else { return nil }
        return FlightQuery(
            origins: [origin.code],
            destinations: [destination.code],
            departureDate: LocalDate(departDate),
            returnDate: isRoundTrip ? LocalDate(returnDate) : nil,
            passengers: passengers,
            cabin: cabin,
            outboundWindow: outboundWindow,
            returnWindow: isRoundTrip ? returnWindow : TimeWindow()
        )
    }

    func swap() {
        (origin, destination) = (destination, origin)
    }

    /// Keeps the return on or after departure.
    func departDateChanged() {
        if returnDate < departDate {
            returnDate = Calendar.current.date(byAdding: .day, value: 7, to: departDate) ?? departDate
        }
    }
}
