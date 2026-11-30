import FlightKit
import SwiftUI

/// One shared engine for the whole app.
let flightClient = FlightSearchClient()

@main
struct TailwindApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Screens reachable from search.
enum Route: Hashable {
    /// Outbound options (or the whole board for one-way).
    case outbound(FlightQuery, includeNearby: Bool)
    /// Return options for a chosen outbound.
    case returns(FlightQuery, Flight)
    /// The picked itinerary, ready to book.
    case summary(FlightQuery, [Flight])
}

struct RootView: View {
    @State private var path: [Route] = []
    @State private var search = SearchModel()

    var body: some View {
        NavigationStack(path: $path) {
            SearchView(model: search, path: $path)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case let .outbound(query, includeNearby):
                        ResultsView(query: query, outbound: nil, includeNearby: includeNearby)
                    case let .returns(query, outbound):
                        ResultsView(query: query, outbound: outbound)
                    case let .summary(query, flights):
                        TripSummaryView(query: query, flights: flights)
                    }
                }
        }
    }
}
