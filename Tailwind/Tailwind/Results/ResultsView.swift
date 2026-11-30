import FlightKit
import SwiftUI

/// Outbound options (`outbound == nil`) or return options for a chosen outbound.
struct ResultsView: View {
    let query: FlightQuery
    let outbound: Flight?
    var includeNearby = false

    @Environment(UserPrefs.self) private var prefs
    @Environment(LibraryStore.self) private var library

    @State private var state: LoadState = .loading
    /// Cheaper options using nearby airports (outbound only).
    @State private var nearby: [Flight] = []
    @State private var loadingNearby = false
    @State private var sort: SortMode = .cheapest
    /// When set, only flights entirely on this airline are listed.
    @State private var airlineFilter: String?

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
            let allRanked = sort == .cheapest
                ? results.flights.rankedCheapest(with: preference)
                : results.flights.rankedBest(with: preference)
            let flights = airlineFilter.map { code in
                allRanked.filter { $0.flight.legs.allSatisfy { $0.airlineCode == code } }
            } ?? allRanked
            let strip = favoriteStrip(allRanked)
            if allRanked.isEmpty {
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

                    if !strip.isEmpty {
                        Section {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(strip, id: \.code) { item in
                                        FavoriteAirlineTile(
                                            code: item.code,
                                            price: Format.price(item.price, currency: query.currency),
                                            selected: airlineFilter == item.code
                                        ) {
                                            withAnimation(.snappy) {
                                                airlineFilter = airlineFilter == item.code ? nil : item.code
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 2)
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                        } header: {
                            Text("Your airlines")
                        }
                    }

                    if let airlineFilter {
                        Section {
                            HStack {
                                Text("Showing \(AirlineBrand.name(for: airlineFilter)) only")
                                    .font(.subheadline.bold())
                                Spacer()
                                Button("Show all") { withAnimation(.snappy) { self.airlineFilter = nil } }
                                    .font(.subheadline)
                            }
                        }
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
                            .swipeActions(edge: .leading) { saveAction(for: ranked.flight, query: query) }
                        }
                    }

                    if airlineFilter == nil {
                        nearbySection(cheapest: results.cheapestFirst.first?.price)
                    }
                }
                .refreshable { await load() }
            }
        }
    }

    /// Cheapest fare per favorite airline that flies this route and isn't
    /// already boosted to the top (in the order the user picked them).
    private func favoriteStrip(_ ranked: [RankedFlight]) -> [StripItem] {
        let boostedAirlines = Set(ranked.filter(\.isBoosted).flatMap { $0.flight.airlineCodes })
        return prefs.settings.favoriteAirlines.compactMap { code in
            guard !boostedAirlines.contains(code) else { return nil }
            let prices = ranked
                .map(\.flight)
                .filter { f in !f.legs.isEmpty && f.legs.allSatisfy { $0.airlineCode == code } }
                .compactMap(\.price)
            return prices.min().map { StripItem(code: code, price: $0) }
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
                    .swipeActions(edge: .leading) { saveAction(for: flight, query: narrowedQuery(for: flight)) }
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

    /// The full trip this row completes, if tapping it would finish the trip
    /// (one-way results, or the return list). `nil` for round-trip outbounds.
    private func completedTrip(_ flight: Flight, query: FlightQuery) -> [Flight]? {
        if let outbound { return [outbound, flight] }
        return query.tripType == .oneWay ? [flight] : nil
    }

    @ViewBuilder
    private func saveAction(for flight: Flight, query: FlightQuery) -> some View {
        if let trip = completedTrip(flight, query: query) {
            let saved = library.isSaved(trip)
            Button {
                withAnimation { library.toggle(query: query, flights: trip) }
            } label: {
                Label(saved ? "Unsave" : "Save", systemImage: saved ? "star.slash" : "star.fill")
            }
            .tint(.yellow)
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

private struct StripItem: Hashable {
    let code: String
    let price: Double
}

/// Brand-colored tile in the "Your airlines" strip.
private struct FavoriteAirlineTile: View {
    let code: String
    let price: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AirlineLogo(code: code, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(AirlineBrand.name(for: code))
                        .font(.subheadline.weight(.heavy))
                        .lineLimit(1)
                    Text("from \(price)")
                        .font(.caption.weight(.semibold))
                        .opacity(0.9)
                }
                .foregroundStyle(AirlineBrand.textColor(for: code))
            }
            .padding(.vertical, 10)
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .background(AirlineBrand.color(for: code), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.95 : 0), lineWidth: 2.5)
            }
            .scaleEffect(selected ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
    }
}
