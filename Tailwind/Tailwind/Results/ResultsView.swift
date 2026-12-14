import FlightKit
import SwiftUI

/// Outbound options (`outbound == nil`) or return options for a chosen outbound.
struct ResultsView: View {
    /// Starts as the search you ran; tapping a nearby day swaps the dates.
    @State private var query: FlightQuery
    let outbound: Flight?
    var includeNearby = false
    /// Shown inside another screen's right pane (iPhone Duo): no nav chrome, no split.
    var embedded = false
    /// Told when a nearby day is picked, so the Search panel can show the new dates.
    var onDatesChange: ((FlightQuery) -> Void)?

    init(query: FlightQuery, outbound: Flight?, includeNearby: Bool = false, embedded: Bool = false,
         onDatesChange: ((FlightQuery) -> Void)? = nil) {
        _query = State(initialValue: query)
        self.outbound = outbound
        self.includeNearby = includeNearby
        self.embedded = embedded
        self.onDatesChange = onDatesChange
    }

    /// Days either side of the search date in the cheaper-days row.
    static let nearbyDaySpan = 3
    /// Cheapest fare per departure date, for the same stay length.
    @State private var dayFares: [LocalDate: DayFare] = [:]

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
        case failed(SearchFailure)
    }

    enum SortMode: Hashable {
        case cheapest, best
    }

    private var isReturnLeg: Bool { outbound != nil }

    @Environment(\.mapStage) private var stage

    var body: some View {
        screen
            .environment(\.travelerCount, query.passengers.total)
            .onAppear {
                // On the map: the plain route for outbound options, or the
                // chosen outbound (with its stops) while picking a return.
                if !embedded { stage?.show(outbound.map { [$0] }) }
            }
    }

    @ViewBuilder
    private var screen: some View {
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
        .task(id: query) {
            if case .loading = state { await load() }
        }
        .sensoryFeedback(.success, trigger: savedPing)
        .sensoryFeedback(.selection, trigger: pick)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if embedded {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        Text(subtitle).font(.caption).foregroundStyle(Theme.secondary)
                    }
                    .padding(.top, 8)
                }
                if showsNearbyDays {
                    NearbyDaysStrip(days: nearbyDays, selected: query.departureDate, fares: dayFares,
                                    currency: query.currency, onPick: switchDay)
                        .transition(.opacity)
                }
                if case let .loaded(results) = state {
                    PriceContextBar(prices: results.flights.compactMap(\.price), currency: query.currency)
                        .transition(.opacity)
                }
                UnderlineTabs(
                    options: [(value: SortMode.cheapest, title: "Cheapest"),
                              (value: SortMode.best, title: "Best")],
                    selection: $sort,
                    note: flightCountNote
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
        .panelScrollHandoff()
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

    /// Points at the filter most likely hiding flights, if one is on.
    private var noFlightsHint: String {
        let window = isReturnLeg ? query.returnWindow : query.outboundWindow
        if query.maxStops == .nonstop && !window.isEmpty {
            return "Try turning off Nonstop only or widening your times in Search options."
        }
        if query.maxStops == .nonstop {
            return "Nothing flies nonstop that day. Try turning off Nonstop only in Search options."
        }
        if !window.isEmpty {
            return "Try widening your times in Search options, or pick another day."
        }
        return "Try different dates or airports."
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
            VStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    if index > 0 {
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, BigRowMetrics.dividerInset)
                    }
                    SkeletonCard()
                }
            }
            .transition(.opacity)

        case let .failed(failure):
            ContentUnavailableView {
                Label(failure.title, systemImage: failure.systemImage)
            } description: {
                Text(failure.message)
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
        let allRanked = ranked(results.flights, preference: preference)
        let flights = airlineFilter.map { code in
            allRanked.filter { $0.flight.legs.allSatisfy { $0.airlineCode == code } }
        } ?? allRanked
        let cheapestID = results.cheapestFirst.first?.id
        let strip = favoriteStrip(allRanked)
        let showsYours = airlineFilter == nil
        let yours = showsYours ? flights.filter(\.isBoosted) : []
        let rest = showsYours ? flights.filter { !$0.isBoosted } : flights

        if allRanked.isEmpty {
            ContentUnavailableView("No flights found", systemImage: "airplane",
                                   description: Text(noFlightsHint))
                .padding(.top, 40)
        } else {
            if !strip.isEmpty {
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
                .padding(.top, 4)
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
                VStack(alignment: .leading, spacing: 0) {
                    ListSectionHeader(title: "Your outbound")
                    FlightCard(flight: outbound, showPrice: false)
                        .padding(.horizontal, 12)
                        .card(radius: 12)
                }
            }

            if !yours.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ListSectionHeader(title: "Your airlines", note: toleranceNote)
                    rows(yours, cheapestID: cheapestID, offset: 0)
                }
                .transition(.opacity)
            }

            VStack(alignment: .leading, spacing: 0) {
                ListSectionHeader(title: isReturnLeg ? "Returns" : (yours.isEmpty ? "Flights" : "All flights"),
                                  note: listNote)
                rows(rest, cheapestID: cheapestID, offset: yours.count)
            }

            if airlineFilter == nil {
                nearbySection(cheapest: results.cheapestFirst.first?.price)
            }
        }
    }

    private func ranked(_ flights: [Flight], preference: AirlinePreference) -> [RankedFlight] {
        switch sort {
        case .cheapest:
            return flights.rankedCheapest(with: preference)
        case .best:
            return flights.rankedBest(with: preference)
        }
    }

    private func rows(_ ranked: [RankedFlight], cheapestID: String?, offset: Int) -> some View {
        HairlineList(items: ranked) { index, item in
            flightLink(item.flight, ranking: item, query: query,
                       isCheapest: sort != .best && item.flight.id == cheapestID && airlineFilter == nil)
                .staggeredAppear(index: offset + index)
        }
        .animation(Theme.spring, value: sort)
        .animation(Theme.spring, value: airlineFilter)
    }

    private var toleranceNote: String {
        switch prefs.settings.tolerance {
        case let .amount(v): "Within \(Format.price(v, currency: query.currency)) of cheapest"
        case let .percent(p): "Within \(Int(p))% of cheapest"
        }
    }

    private var listNote: String {
        let order = switch sort {
        case .cheapest: "Cheapest first"
        case .best: "Google's best first"
        }
        return query.tripType == .roundTrip ? "\(order) · round-trip prices" : order
    }

    private var flightCountNote: String? {
        if case let .loaded(results) = state { return "\(results.flights.count) flights" }
        return nil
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
                    .padding(.horizontal, 8)
                    .background(selected ? Theme.card : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Theme.accent).frame(width: 3, height: selected ? 28 : 0).offset(x: -2)
                    }
                    .padding(.horizontal, -8)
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
            VStack(alignment: .leading, spacing: 0) {
                ListSectionHeader(title: "Nearby airports", note: "Cheaper than yours")
                HairlineList(items: nearby) { index, flight in
                    flightLink(flight, query: narrowedQuery(for: flight), badge: AnyView(nearbyBadge(flight, cheapest: cheapest)))
                        .staggeredAppear(index: index)
                }
                if query.tripType == .roundTrip {
                    Text("Round-trip prices assume returning between the same airports and may change slightly.")
                        .font(.caption)
                        .foregroundStyle(Theme.tertiary)
                        .padding(.top, 8)
                }
            }
            .transition(.opacity)
        }
    }

    private func nearbyBadge(_ flight: Flight, cheapest: Double?) -> some View {
        HStack(spacing: 6) {
            Text("\(flight.origin ?? "") → \(flight.destination ?? "")")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.secondary)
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
                let saving = !library.isSaved(trip)
                withAnimation(Theme.spring) { library.toggle(query: query, flights: trip) }
                if saving {
                    SoundFX.chime.play()
                    Task { await Notifier.requestPermissionIfNeeded() }
                }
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
        var trip = query.tripType == .roundTrip ? "Round trip" : "One way"
        if query.passengers.total > 1 { trip += " · \(query.passengers.shortSummary)" }
        if query.cabin != .economy { trip += " · \(query.cabin.title)" }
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

    // MARK: Nearby days

    /// Outbound only: the return list belongs to one outbound date.
    private var nearbyDays: [LocalDate] {
        let span = Self.nearbyDaySpan
        let today = LocalDate(Date())
        return (-span...span).map { query.departureDate.addingDays($0) }.filter { $0 >= today }
    }

    private var showsNearbyDays: Bool {
        guard outbound == nil, nearbyDays.count > 1 else { return false }
        // Hidden until the main search is in, and when every day came up empty.
        guard case .loaded = state else { return false }
        return nearbyDays.contains { dayFares[$0] != DayFare.empty }
    }

    /// Search another departure, keeping the stay length.
    private func switchDay(_ day: LocalDate) {
        var q = query
        if let ret = q.returnDate {
            q.returnDate = day.addingDays(q.departureDate.days(until: ret))
        }
        q.departureDate = day
        withAnimation(Theme.spring) {
            query = q
            state = .loading
            nearby = []
            airlineFilter = nil
            pick = nil
        }
        onDatesChange?(q)
    }

    /// Prices the nearby days not priced yet, two at a time, after the main
    /// search. A throttled sweep just stops; days it didn't reach show a dash.
    private func loadNearbyDays() async {
        let missing = nearbyDays.filter { dayFares[$0] == nil || dayFares[$0] == .loading }
        guard !missing.isEmpty else { return }
        for day in missing { dayFares[day] = .loading }
        do {
            for try await price in flightClient.searchDates(query, departures: missing) {
                dayFares[price.departure] = price.price.map(DayFare.price) ?? DayFare.empty
            }
        } catch {
            // Throttled, or the view went away.
        }
        if Task.isCancelled {
            // Another day was picked; its own sweep picks these up.
            for day in missing where dayFares[day] == .loading { dayFares[day] = nil }
            return
        }
        for day in missing where dayFares[day] == .loading { dayFares[day] = DayFare.empty }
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
            if outbound == nil {
                // Results already hold this day's cheapest, so it costs nothing.
                dayFares[query.departureDate] = results.flights.compactMap(\.price).min()
                    .map(DayFare.price) ?? DayFare.empty
            }
            if includeNearby && outbound == nil {
                await loadNearby(cheapest: results.cheapestFirst.first?.price)
            }
            if outbound == nil {
                await loadNearbyDays()
            }
        } catch is CancellationError {
            // View went away mid-load; it reloads when it comes back.
        } catch let error as URLError where error.code == .cancelled {
            // Same as above.
        } catch {
            withAnimation(Theme.spring) { state = .failed(SearchFailure(error)) }
        }
    }
}

private struct StripItem: Hashable {
    let code: String
    let price: Double
}

/// A favorite airline's cheapest fare on this route; tap to show only that airline.
private struct FavoriteAirlineTile: View {
    let code: String
    let price: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                LiveryChip(codes: [code], size: 24)
                Text(AirlineBrand.name(for: code))
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Text(price)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
            }
            .foregroundStyle(.primary)
            .pill(height: 32, leadingIcon: 24)
            .background(selected ? Theme.raised : Theme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: selected)
    }
}

/// Text tabs with a sliding orange underline.
struct UnderlineTabs<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var note: String? = nil
    @Namespace private var underline

    var body: some View {
        HStack(alignment: .bottom, spacing: 20) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let selected = option.value == selection
                Button {
                    withAnimation(Theme.spring) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(selected ? Color.primary : Theme.secondary)
                        .padding(.bottom, 8)
                        .overlay(alignment: .bottom) {
                            if selected {
                                Rectangle().fill(Theme.accent).frame(height: 2)
                                    .matchedGeometryEffect(id: "underline", in: underline)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Theme.tertiary)
                    .padding(.bottom, 8)
                    .contentTransition(.numericText())
            }
        }
        .frame(height: 36, alignment: .bottom)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Where this search's fares sit: the full range, where most fares fall, and the cheapest.
private struct PriceContextBar: View {
    let prices: [Double]
    let currency: String

    var body: some View {
        let sorted = prices.sorted()
        if sorted.count >= 4, let low = sorted.first, let high = sorted.last, high > low {
            let q1 = sorted[sorted.count / 4]
            let q3 = sorted[(sorted.count * 3) / 4]
            let span = high - low
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("From \(Format.price(low, currency: currency))")
                        .font(.footnote.weight(.medium))
                    Spacer()
                    Text("Most fares \(Format.price(q1, currency: currency))–\(Format.price(q3, currency: currency))")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised).frame(height: 6)
                        Capsule().fill(Color(hex: 0x4A4A53))
                            .frame(width: max(6, w * (q3 - q1) / span), height: 6)
                            .offset(x: w * (q1 - low) / span)
                        Circle().fill(Theme.accent)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(Theme.card, lineWidth: 2))
                    }
                    .frame(height: 12)
                }
                .frame(height: 12)
            }
            .padding(12)
            .card(radius: 12)
            .accessibilityElement(children: .combine)
        }
    }
}
