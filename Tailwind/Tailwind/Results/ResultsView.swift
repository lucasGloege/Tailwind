import FlightKit
import SwiftUI

/// Outbound options (`outbound == nil`) or return options for a chosen outbound.
struct ResultsView: View {
    let query: FlightQuery
    let outbound: Flight?
    var includeNearby = false

    @Environment(UserPrefs.self) private var prefs

    @State private var state: LoadState = .loading
    /// Cheaper options using nearby airports (outbound only).
    @State private var nearby: [Flight] = []
    @State private var loadingNearby = false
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
            let preference = prefs.settings.airlinePreference
            let flights = sort == .cheapest
                ? results.flights.rankedCheapest(with: preference)
                : results.flights.rankedBest(with: preference)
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
                        ForEach(flights) { ranked in
                            NavigationLink(value: nextRoute(for: ranked.flight)) {
                                FlightRow(flight: ranked.flight, ranking: ranked)
                            }
                        }
                    }

                    nearbySection(cheapest: results.cheapestFirst.first?.price)
                }
                .refreshable { await load() }
            }
        }
    }

    @ViewBuilder
    private func nearbySection(cheapest: Double?) -> some View {
        if loadingNearby {
            Section("Nearby airports") {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Checking nearby airports…").foregroundStyle(.secondary)
                }
            }
        } else if !nearby.isEmpty {
            Section {
                ForEach(nearby) { flight in
                    NavigationLink(value: nextRoute(for: flight, query: narrowedQuery(for: flight))) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text("\(flight.origin ?? "") → \(flight.destination ?? "")")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                                if let cheapest, let price = flight.price, price < cheapest {
                                    Text("Save \(Format.price(cheapest - price, currency: flight.currency))")
                                        .font(.caption.bold())
                                        .foregroundStyle(.green)
                                }
                            }
                            FlightRow(flight: flight)
                        }
                    }
                }
            } header: {
                Text("Cheaper from nearby airports")
            } footer: {
                if query.tripType == .roundTrip {
                    Text("Round-trip prices assume returning between the same airports and may change slightly.")
                }
            }
        }
    }

    /// The query re-pointed at the exact airports a nearby flight uses.
    private func narrowedQuery(for flight: Flight) -> FlightQuery {
        var q = query
        if let o = flight.origin { q.origins = [o] }
        if let d = flight.destination { q.destinations = [d] }
        return q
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

    private func nextRoute(for flight: Flight, query: FlightQuery? = nil) -> Route {
        let query = query ?? self.query
        if let outbound { return .summary(query, [outbound, flight]) }
        if query.tripType == .roundTrip { return .returns(query, flight) }
        return .summary(query, [flight])
    }

    private func loadNearby(cheapest: Double?) async {
        loadingNearby = true
        defer { loadingNearby = false }
        guard let results = try? await flightClient.searchNearby(query) else {
            nearby = []
            return
        }
        // Only worth showing when it beats the cheapest exact-airport fare.
        nearby = Array(
            results.cheapestFirst
                .filter { f in
                    guard let p = f.price else { return false }
                    return cheapest.map { p < $0 } ?? true
                }
                .prefix(5)
        )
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
            if includeNearby && outbound == nil {
                await loadNearby(cheapest: results.cheapestFirst.first?.price)
            }
        } catch is CancellationError {
            // View went away mid-load; it reloads when it comes back.
        } catch let error as URLError where error.code == .cancelled {
            // Same as above.
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
