import FlightKit
import SwiftUI

/// Outbound options (`outbound == nil`) or return options for a chosen outbound.
struct ResultsView: View {
    let query: FlightQuery
    let outbound: Flight?

    @State private var state: LoadState = .loading
    @State private var sort: SortMode = .cheapest

    enum LoadState {
        case loading
        case loaded(SearchResults)
        case failed(String)
    }

    enum SortMode: String, CaseIterable, Identifiable {
        case cheapest = "Cheapest"
        case best = "Best"
        var id: String { rawValue }
    }

    private var isReturnLeg: Bool { outbound != nil }

    var body: some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if case .loading = state { await load() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView(isReturnLeg ? "Finding return flights…" : "Finding flights…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case let .failed(message):
            ContentUnavailableView {
                Label("Couldn't load flights", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") {
                    state = .loading
                    Task { await load() }
                }
                .buttonStyle(.borderedProminent)
            }

        case let .loaded(results):
            let flights = sort == .cheapest ? results.cheapestFirst : results.best
            if flights.isEmpty {
                ContentUnavailableView("No flights found", systemImage: "airplane",
                                       description: Text("Try different dates or airports."))
            } else {
                List {
                    Section {
                        Picker("Sort", selection: $sort) {
                            ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        Text(subtitle(count: flights.count))
                    }

                    if let outbound {
                        Section("Your outbound") {
                            FlightRow(flight: outbound, showPrice: false)
                        }
                    }

                    Section(isReturnLeg ? "Returns · round-trip prices" : sectionTitle) {
                        ForEach(flights) { flight in
                            NavigationLink(value: nextRoute(for: flight)) {
                                FlightRow(flight: flight)
                            }
                        }
                    }
                }
                .refreshable { await load() }
            }
        }
    }

    private var title: String {
        let from = query.origins.joined(separator: "/")
        let to = query.destinations.joined(separator: "/")
        return isReturnLeg ? "\(to) → \(from)" : "\(from) → \(to)"
    }

    private var sectionTitle: String {
        query.tripType == .roundTrip ? "Outbound · round-trip prices" : "Flights"
    }

    private func subtitle(count: Int) -> String {
        let date = isReturnLeg ? query.returnDate?.displayString ?? "" : query.departureDate.displayString
        return "\(date) · \(count) flight\(count == 1 ? "" : "s")"
    }

    private func nextRoute(for flight: Flight) -> Route {
        if let outbound { return .summary(query, [outbound, flight]) }
        if query.tripType == .roundTrip { return .returns(query, flight) }
        return .summary(query, [flight])
    }

    private func load() async {
        do {
            let results: SearchResults
            if let outbound {
                results = try await flightClient.searchReturns(query, outbound: outbound)
            } else {
                results = try await flightClient.searchOutbound(query)
            }
            state = .loaded(results)
        } catch is CancellationError {
            // View went away mid-load; it reloads when it comes back.
        } catch let error as URLError where error.code == .cancelled {
            // Same as above.
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
