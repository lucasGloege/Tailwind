import FlightKit
import SwiftUI

/// Outbound options (`outbound == nil`) or return options for a chosen outbound.
struct ResultsView: View {
    let query: FlightQuery
    let outbound: Flight?
    var includeNearby = false
    /// Shown inside another screen's right pane (iPhone Duo): no nav chrome, no split.
    var embedded = false

    @Environment(UserPrefs.self) private var prefs
    @Environment(LibraryStore.self) private var library

    @State private var state: LoadState = .loading
    /// Cheaper options using nearby airports (outbound only).
    @State private var nearby: [Flight] = []
    @State private var loadingNearby = false
    @State private var sort: SortMode = .cheapest
    /// When set, only flights entirely on this airline are listed.
    @State private var airlineFilter: String?
    @State private var savedPing = 0
    /// The flight shown in the right pane on wide screens.
    @State private var pick: Pick?
    @Environment(\.horizontalSizeClass) private var hSize

    private struct Pick: Equatable {
        let flight: Flight
        let query: FlightQuery
    }

    /// List on the left, selection on the right (iPhone Duo open).
    private var isSplit: Bool { hSize == .regular && !embedded }

    enum LoadState {
        case loading
        case loaded(SearchResults)
        case failed(String)
    }

    enum SortMode: Hashable {
        case cheapest, best
    }

    private var isReturnLeg: Bool { outbound != nil }

    var body: some View {
        Group {
            if isSplit {
                HStack(alignment: .top, spacing: Theme.columnGap) {
                    list.frame(maxWidth: .infinity)
                    detailPane.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .padding(.horizontal, 24)
                .screenBackground()
            } else if embedded {
                list
            } else {
                list.screenBackground()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embedded {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(title).font(.headline)
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(Theme.secondary)
                            .contentTransition(.numericText())
                    }
                }
            }
        }
        .task {
            if case .loading = state { await load() }
        }
        .sensoryFeedback(.success, trigger: savedPing)
        .sensoryFeedback(.selection, trigger: pick)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if embedded {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        Text(subtitle).font(.caption).foregroundStyle(Theme.secondary)
                    }
                    .padding(.top, 8)
                }
                PillSegmented(
                    options: [(value: SortMode.cheapest, title: "Cheapest"), (value: SortMode.best, title: "Best")],
                    selection: $sort
                )
                .disabled(!isLoaded)
                .opacity(isLoaded ? 1 : 0.5)

                content
            }
            .padding(.horizontal, isSplit || embedded ? 0 : Theme.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 32)
            .readableWidth(isSplit || embedded ? .infinity : Theme.readableWidth)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
    }

    // MARK: Right pane (wide screens)

    @ViewBuilder
    private var detailPane: some View {
        if let pick {
            Group {
                if outbound == nil && pick.query.tripType == .roundTrip {
                    ResultsView(query: pick.query, outbound: pick.flight, embedded: true)
                } else {
                    TripSummaryView(
                        query: pick.query,
                        flights: completedTrip(pick.flight, query: pick.query) ?? [pick.flight],
                        embedded: true
                    )
                    .padding(.top, 8)
                }
            }
            .id(pick.flight.id)
            .transition(.opacity.combined(with: .offset(y: 8)))
        } else {
            ContentUnavailableView(
                "Pick a flight",
                systemImage: "airplane",
                description: Text(outbound == nil && query.tripType == .roundTrip
                                  ? "Its return options show up here"
                                  : "The full trip shows up here")
            )
            .padding(.top, 96)
        }
    }

    private var isLoaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            VStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { _ in SkeletonCard() }
            }
            .transition(.opacity)

        case let .failed(message):
            ContentUnavailableView {
                Label("Couldn't load flights", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") {
                    withAnimation(Theme.spring) { state = .loading }
                    Task { await load() }
                }
                .buttonStyle(PrimaryButtonStyle())
                .frame(width: 180)
            }
            .padding(.top, 40)

        case let .loaded(results):
            loaded(results)
        }
    }

    @ViewBuilder
    private func loaded(_ results: SearchResults) -> some View {
        let preference = prefs.settings.airlinePreference
        let allRanked = sort == .cheapest
            ? results.flights.rankedCheapest(with: preference)
            : results.flights.rankedBest(with: preference)
        let flights = airlineFilter.map { code in
            allRanked.filter { $0.flight.legs.allSatisfy { $0.airlineCode == code } }
        } ?? allRanked
        let cheapestID = results.cheapestFirst.first?.id
        let strip = favoriteStrip(allRanked)

        if allRanked.isEmpty {
            ContentUnavailableView("No flights found", systemImage: "airplane",
                                   description: Text("Try different dates, times or airports."))
                .padding(.top, 40)
        } else {
            if !strip.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your airlines")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(strip, id: \.code) { item in
                                FavoriteAirlineTile(
                                    code: item.code,
                                    price: Format.price(item.price, currency: query.currency),
                                    selected: airlineFilter == item.code
                                ) {
                                    withAnimation(Theme.spring) {
                                        airlineFilter = airlineFilter == item.code ? nil : item.code
                                    }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                }
                .transition(.opacity)
            }

            if let airlineFilter {
                HStack {
                    Text("Showing \(AirlineBrand.name(for: airlineFilter)) only")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Button("Show all") { withAnimation(Theme.spring) { self.airlineFilter = nil } }
                        .font(.subheadline)
                }
                .padding(.horizontal, Theme.cardPadding)
                .frame(height: Theme.rowHeight)
                .card()
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let outbound {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your outbound")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                    FlightCard(flight: outbound, showPrice: false)
                        .opacity(0.85)
                }
            }

            Text(isReturnLeg ? "Returns · round-trip prices" : sectionTitle)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondary)
                .padding(.top, 2)

            LazyVStack(spacing: 8) {
                ForEach(Array(flights.enumerated()), id: \.element.id) { index, ranked in
                    flightLink(ranked.flight, ranking: ranked, query: query,
                               isCheapest: sort == .cheapest && ranked.flight.id == cheapestID && airlineFilter == nil)
                        .staggeredAppear(index: index)
                }
            }
            .animation(Theme.spring, value: sort)
            .animation(Theme.spring, value: airlineFilter)

            if airlineFilter == nil {
                nearbySection(cheapest: results.cheapestFirst.first?.price)
            }
        }
    }

    @ViewBuilder
    private func flightLink(_ flight: Flight, ranking: RankedFlight? = nil, query: FlightQuery,
                            isCheapest: Bool = false, badge: AnyView? = nil) -> some View {
        if isSplit {
            let selected = pick?.flight.id == flight.id
            Button {
                withAnimation(Theme.spring) { pick = Pick(flight: flight, query: query) }
            } label: {
                FlightCard(flight: flight, ranking: ranking, isCheapest: isCheapest, badge: badge)
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .strokeBorder(Theme.accent, lineWidth: selected ? 1.5 : 0)
                    }
            }
            .buttonStyle(PressableStyle())
            .contextMenu { saveMenu(for: flight, query: query) }
        } else {
            NavigationLink(value: nextRoute(for: flight, query: query)) {
                FlightCard(flight: flight, ranking: ranking, isCheapest: isCheapest, badge: badge)
            }
            .buttonStyle(PressableStyle())
            .zoomSource(id: flight.id)
            .contextMenu { saveMenu(for: flight, query: query) }
        }
    }

    // MARK: Nearby

    @ViewBuilder
    private func nearbySection(cheapest: Double?) -> some View {
        if loadingNearby {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking nearby airports…")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.top, 8)
            .transition(.opacity)
        } else if !nearby.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cheaper from nearby airports")
                    .font(.title3.weight(.semibold))
                    .padding(.top, 12)
                ForEach(Array(nearby.enumerated()), id: \.element.id) { index, flight in
                    flightLink(flight, query: narrowedQuery(for: flight), badge: AnyView(nearbyBadge(flight, cheapest: cheapest)))
                        .staggeredAppear(index: index)
                }
                if query.tripType == .roundTrip {
                    Text("Round-trip prices assume returning between the same airports and may change slightly.")
                        .font(.caption)
                        .foregroundStyle(Theme.tertiary)
                }
            }
            .transition(.opacity)
        }
    }

    private func nearbyBadge(_ flight: Flight, cheapest: Double?) -> some View {
        HStack(spacing: 6) {
            Text("\(flight.origin ?? "") → \(flight.destination ?? "")")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Theme.raised, in: Capsule())
            if let cheapest, let price = flight.price, price < cheapest {
                Text("Save \(Format.price(cheapest - price, currency: flight.currency))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.priceDown)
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

    // MARK: Saving

    /// The full trip this card completes, if tapping it would finish the trip
    /// (one-way results, or the return list). `nil` for round-trip outbounds.
    private func completedTrip(_ flight: Flight, query: FlightQuery) -> [Flight]? {
        if let outbound { return [outbound, flight] }
        return query.tripType == .oneWay ? [flight] : nil
    }

    @ViewBuilder
    private func saveMenu(for flight: Flight, query: FlightQuery) -> some View {
        if let trip = completedTrip(flight, query: query) {
            let saved = library.isSaved(trip)
            Button(saved ? "Remove from Saved" : "Save trip", systemImage: saved ? "star.slash" : "star") {
                withAnimation(Theme.spring) { library.toggle(query: query, flights: trip) }
                savedPing += 1
            }
        }
    }

    // MARK: Favorite airlines strip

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

    // MARK: Text

    private var title: String {
        let from = query.origins.joined(separator: "/")
        let to = query.destinations.joined(separator: "/")
        return isReturnLeg ? "\(to) → \(from)" : "\(from) → \(to)"
    }

    private var subtitle: String {
        let date = isReturnLeg ? query.returnDate?.displayString ?? "" : query.departureDate.displayString
        let trip = query.tripType == .roundTrip ? "Round trip" : "One way"
        if case let .loaded(results) = state {
            let n = results.flights.count
            return "\(date) · \(trip) · \(n) flight\(n == 1 ? "" : "s")"
        }
        return "\(date) · \(trip)"
    }

    private var sectionTitle: String {
        query.tripType == .roundTrip ? "Outbound · round-trip prices" : "Flights"
    }

    private func nextRoute(for flight: Flight, query: FlightQuery) -> Route {
        if let outbound { return .summary(query, [outbound, flight]) }
        if query.tripType == .roundTrip { return .returns(query, flight) }
        return .summary(query, [flight])
    }

    // MARK: Loading

    private func loadNearby(cheapest: Double?) async {
        withAnimation(Theme.spring) { loadingNearby = true }
        guard let results = try? await flightClient.searchNearby(query) else {
            withAnimation(Theme.spring) { nearby = []; loadingNearby = false }
            return
        }
        // Only worth showing when it beats the cheapest exact-airport fare.
        let cheaper = Array(
            results.cheapestFirst
                .filter { f in
                    guard let p = f.price else { return false }
                    return cheapest.map { p < $0 } ?? true
                }
                .prefix(5)
        )
        withAnimation(Theme.spring) {
            nearby = cheaper
            loadingNearby = false
        }
    }

    private func load() async {
        do {
            let results: SearchResults
            if let outbound {
                results = try await flightClient.searchReturns(query, outbound: outbound)
            } else {
                results = try await flightClient.searchOutbound(query)
            }
            withAnimation(Theme.spring) { state = .loaded(results) }
            if includeNearby && outbound == nil {
                await loadNearby(cheapest: results.cheapestFirst.first?.price)
            }
        } catch is CancellationError {
            // View went away mid-load; it reloads when it comes back.
        } catch let error as URLError where error.code == .cancelled {
            // Same as above.
        } catch {
            withAnimation(Theme.spring) { state = .failed(error.localizedDescription) }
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
            HStack(spacing: 8) {
                AirlineLogo(code: code, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(AirlineBrand.name(for: code))
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                    Text("from \(price)")
                        .font(.caption2)
                        .monospacedDigit()
                        .opacity(0.9)
                }
                .foregroundStyle(AirlineBrand.textColor(for: code))
            }
            .padding(.vertical, 8)
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .background(AirlineBrand.color(for: code), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.9 : 0), lineWidth: 2)
            }
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: selected)
    }
}
