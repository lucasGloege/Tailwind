import Charts
import FlightKit
import SwiftUI

/// The chosen itinerary: boarding-pass header, a timeline per flight, Book.
struct TripSummaryView: View {
    let query: FlightQuery
    /// The flights this screen was opened with.
    private let openedFlights: [Flight]

    init(query: FlightQuery, flights: [Flight], embedded: Bool = false) {
        self.query = query
        self.openedFlights = flights
        self.embedded = embedded
    }

    @Environment(\.openURL) private var openURL
    @Environment(LibraryStore.self) private var library

    /// The saved trip, once found: a route watch swaps its flights at each
    /// check, so after that it's followed by id rather than by flights.
    @State private var tripID: UUID?

    private var savedTrip: SavedTrip? {
        if let tripID, let trip = library.trip(tripID) { return trip }
        let key = SavedTrip.key(openedFlights)
        return library.trips.first { $0.key == key }
    }

    private var isSaved: Bool { savedTrip != nil }

    /// One flight for one-way; outbound + return for round trip. A route
    /// watch shows whichever flights are cheapest now.
    private var flights: [Flight] {
        if let trip = savedTrip, trip.watchesRoute, !trip.flights.isEmpty { return trip.flights }
        return openedFlights
    }

    /// The last pick carries the trip total (return prices are round-trip
    /// totals). A saved trip shows its latest checked price, not the one
    /// from when this screen was opened or the trip was saved.
    private var total: Flight? {
        guard var last = flights.last else { return nil }
        if let latest = savedTrip?.latestPrice { last.price = latest }
        return last
    }

    /// Shown inside another screen (the right pane on iPhone Duo): no
    /// navigation chrome; Save and Book sit inline.
    var embedded = false

    @State private var showTargetEditor = false
    @State private var targetText = ""

    /// The map behind this screen, when there is one (Search and Trips).
    @Environment(\.mapStage) private var stage

    var body: some View {
        ScrollView {
            content
                .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .panelScrollHandoff()
        .screenBackground()
        .safeAreaInset(edge: .bottom) {
            if embedded {
                HStack(spacing: 8) {
                    saveButton
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    bookButton
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.vertical, 8)
                .background(Theme.background)
            } else {
                bookButton
                    .padding(.horizontal, Theme.screenPadding)
                    .readableWidth()
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .background(Theme.background)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embedded {
                ToolbarItem(placement: .topBarTrailing) { saveButton }
            }
        }
        .alert("Target price", isPresented: $showTargetEditor) {
            TextField("Price", text: $targetText)
                .keyboardType(.numberPad)
            Button("Set") {
                if let trip = savedTrip, let value = Double(targetText.filter(\.isNumber)) {
                    library.setTarget(trip.id, value)
                    Task { await Notifier.requestPermissionIfNeeded() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("We'll let you know when the trip costs this much or less.")
        }
        .onAppear {
            stage?.show(flights)
            tripID = savedTrip?.id
        }
        .onChange(of: savedTrip?.id) { _, id in if let id { tripID = id } }
        .onChange(of: flights.map(\.id)) { stage?.show(flights) }
    }

    /// Title, pass, Trip Tip, controls and facts. The map lives behind the panel.
    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                if let countdown {
                    Text(countdown).font(.footnote).foregroundStyle(Theme.secondary)
                }
            }
            .padding(.top, 4)

            details
            if let trip = savedTrip {
                PriceHistoryCard(trip: trip)
                tripControls(trip)
            }
            goodToKnow
        }
        .padding(.horizontal, Theme.screenPadding)
        .readableWidth()
        .frame(maxWidth: .infinity)
    }

    private var title: String {
        let o = flights.first?.origin ?? query.origins.first ?? ""
        let d = flights.first?.destination ?? query.destinations.first ?? ""
        let oc = Directory.airport(o)?.city ?? o
        let dc = Directory.airport(d)?.city ?? d
        return "\(oc) to \(dc)"
    }

    private var countdown: String? {
        guard let date = flights.first?.departure?.date else { return nil }
        let days = LocalDate(Date()).days(until: date)
        switch days {
        case ..<0: return nil
        case 0: return "today"
        case 1: return "tomorrow"
        default: return "in \(days) days"
        }
    }

    // MARK: Booked + target

    private func tripControls(_ trip: SavedTrip) -> some View {
        VStack(spacing: 0) {
            Toggle(isOn: Binding(get: { trip.isBooked }, set: { on in
                withAnimation(Theme.spring) { library.setBooked(trip.id, on) }
                if on { Task { await Notifier.requestPermissionIfNeeded() } }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Booked")
                    Text(trip.isBooked ? "Countdown and check-in reminders are on" : "Turn on after you book for reminders")
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .tint(Theme.accent)
            .padding(.horizontal, Theme.cardPadding)
            .frame(minHeight: 56)

            if !trip.isBooked {
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, Theme.cardPadding)
                Toggle(isOn: Binding(get: { trip.watchesRoute }, set: { on in
                    withAnimation(Theme.spring) { library.setTracksRoute(trip.id, on) }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Any flight these days")
                        Text(routeCaption(trip))
                            .font(.caption)
                            .foregroundStyle(trip.unavailable && !trip.watchesRoute ? Theme.warning : Theme.secondary)
                    }
                }
                .tint(Theme.accent)
                .padding(.horizontal, Theme.cardPadding)
                .frame(minHeight: 56)

                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, Theme.cardPadding)
                Menu {
                    let base = trip.currentPrice ?? 0
                    ForEach([5, 10, 15], id: \.self) { pct in
                        let value = (base * (1 - Double(pct) / 100)).rounded()
                        Button("\(pct)% less · \(Format.price(value, currency: trip.currency))") {
                            library.setTarget(trip.id, value)
                            Task { await Notifier.requestPermissionIfNeeded() }
                        }
                    }
                    Button("Custom…") {
                        targetText = trip.targetPrice.map { String(Int($0)) } ?? ""
                        showTargetEditor = true
                    }
                    if trip.targetPrice != nil {
                        Button("Remove target", role: .destructive) { library.setTarget(trip.id, nil) }
                    }
                } label: {
                    HStack {
                        Text("Target price").foregroundStyle(.primary)
                        Spacer()
                        Text(trip.targetPrice.map { Format.price($0, currency: trip.currency) } ?? "Off")
                            .monospacedDigit()
                            .foregroundStyle(trip.targetPrice == nil ? Theme.secondary : Theme.accent)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(Theme.tertiary)
                    }
                    .padding(.horizontal, Theme.cardPadding)
                    .frame(height: 48)
                    .contentShape(Rectangle())
                }
            }

            if let deal = trip.nearbyDeal, !trip.isBooked {
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, Theme.cardPadding)
                HStack {
                    Text("Cheaper nearby")
                    Spacer()
                    Text("\(deal.origin) → \(deal.destination) · \(Format.price(deal.price, currency: trip.currency))")
                        .monospacedDigit()
                        .foregroundStyle(Theme.priceDown)
                }
                .font(.subheadline)
                .padding(.horizontal, Theme.cardPadding)
                .frame(height: 48)
            }
        }
        .card()
    }

    private func routeCaption(_ trip: SavedTrip) -> String {
        if trip.watchesRoute {
            if trip.unavailable { return "No flights found on these dates at the last check" }
            let names = trip.flights.compactMap { f in f.legs.first.map { "\($0.airlineCode) \($0.flightNumber)" } }
            return names.isEmpty ? "Follows the cheapest flight" : "Follows the cheapest flight, now \(names.joined(separator: " + "))"
        }
        if trip.unavailable { return "This flight is gone. Turn on to follow the cheapest one" }
        return "Off: watches only this flight"
    }

    // MARK: Good to know

    private var goodToKnow: some View {
        let facts = TripFacts(flights: flights, cabin: query.cabin)
        return VStack(alignment: .leading, spacing: 0) {
            ListSectionHeader(title: "Good to know")
            ForEach(Array(facts.rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(row.0)
                    Spacer(minLength: 8)
                    Text(row.1)
                        .foregroundStyle(row.0 == "Fare type" || row.0.hasPrefix("Airport change") || row.0.hasPrefix("Self-transfer")
                                         ? Theme.warning : Theme.secondary)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                }
                .font(.subheadline)
                .padding(.vertical, 12)
            }
        }
    }

    private var details: some View {
        VStack(spacing: 12) {
            BoardingPass(query: query, flights: flights, total: total, priceChange: savedTrip?.priceChange,
                         onTear: book)

            TripTipCard(flights: flights, cabin: query.cabin)

            ForEach(Array(flights.enumerated()), id: \.offset) { index, flight in
                FlightTimelineCard(
                    label: flights.count > 1 ? (index == 0 ? "Outbound" : "Return") : "Flight",
                    flight: flight,
                    startExpanded: false
                )
            }

            if flights.contains(where: \.isSeparateTickets) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                    Text("Separate tickets. If you miss a connection, the next airline isn't required to rebook you.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(Theme.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }

    private var saveButton: some View {
        Button(isSaved ? "Saved" : "Save", systemImage: isSaved ? "star.fill" : "star") {
            let saving = !library.isSaved(flights)
            withAnimation(Theme.spring) { library.toggle(query: query, flights: flights) }
            if saving {
                SoundFX.chime.play()
                Task { await Notifier.requestPermissionIfNeeded() }
            }
        }
        .tint(isSaved ? Theme.accent : .primary)
        // Star swaps with a soft blur and pulses once when you save.
        .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
        .symbolEffect(.bounce, value: isSaved)
        .sensoryFeedback(.success, trigger: isSaved)
    }

    private func book() {
        openURL(flightClient.bookingURL(for: flights, query: query))
    }

    private var bookButton: some View {
        Button {
            book()
        } label: {
            HStack(spacing: 6) {
                Text("Book on Google Flights")
                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .buttonStyle(PrimaryButtonStyle())
    }
}

// MARK: - Boarding pass

/// A paper boarding pass: the outbound airline's livery on top, the details on
/// paper, the total, and the return torn off at the bottom in its airline's livery.
private struct BoardingPass: View {
    let query: FlightQuery
    let flights: [Flight]
    let total: Flight?
    /// Price movement since saving, when this trip is saved.
    let priceChange: Double?
    /// Pull the return stub down to tear it off and book.
    var onTear: (() -> Void)? = nil

    @State private var replay = 0
    @State private var tearOffset: CGFloat = 0
    // The price and airport codes grow with the reader's text size, up to
    // half again, so the pass keeps its shape.
    @ScaledMetric(relativeTo: .largeTitle) private var priceSize: CGFloat = 40
    @ScaledMetric(relativeTo: .title) private var codeSize: CGFloat = 26
    @State private var torn = false

    private var outbound: Flight? { flights.first }
    private var returnFlight: Flight? { flights.count > 1 ? flights.last : nil }

    private var origin: String { outbound?.origin ?? query.origins.first ?? "" }
    private var destination: String { outbound?.destination ?? query.destinations.first ?? "" }

    private func city(_ code: String) -> String {
        Directory.airport(code)?.city ?? Directory.airport(code)?.name ?? ""
    }

    private func mainAirline(_ flight: Flight?) -> String {
        flight?.primaryAirlineCode ?? flight?.legs.first?.airlineCode ?? ""
    }

    private var cabin: String {
        switch query.cabin {
        case .economy: "Economy"
        case .premiumEconomy: "Premium economy"
        case .business: "Business"
        case .first: "First"
        }
    }

    private var travelers: String {
        query.passengers.shortSummary
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                paper
            }
            .clipShape(UnevenRoundedRectangle(
                topLeadingRadius: 20,
                bottomLeadingRadius: returnFlight == nil ? 20 : 0,
                bottomTrailingRadius: returnFlight == nil ? 20 : 0,
                topTrailingRadius: 20,
                style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { replay += 1 }

            if let returnFlight {
                TicketTear(notch: Theme.background, stroke: Theme.paperRule)
                    .background(Theme.paper)
                stub(returnFlight)
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20, style: .continuous))
                    .offset(y: torn ? 420 : tearOffset)
                    .rotationEffect(.degrees(torn ? 9 : Double(tearOffset) * 0.05), anchor: .topLeading)
                    .opacity(torn ? 0 : 1)
                    .gesture(tearGesture)
                    .sensoryFeedback(.impact(weight: .heavy), trigger: torn) { _, new in new }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: replay)
        .accessibilityElement(children: .contain)
    }

    // MARK: Tear to book

    private var tearGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard onTear != nil, !torn else { return }
                tearOffset = max(0, value.translation.height * 0.6)
            }
            .onEnded { value in
                guard onTear != nil, !torn else { return }
                if value.translation.height > 110 {
                    tear()
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { tearOffset = 0 }
                }
            }
    }

    private func tear() {
        SoundFX.tear.play()
        withAnimation(.easeIn(duration: 0.35)) { torn = true }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            onTear?()
            // Put the stub back for when you return to the app.
            try? await Task.sleep(for: .milliseconds(850))
            tearOffset = 0
            withAnimation(.easeOut(duration: 0.3)) { torn = false }
        }
    }

    // MARK: Livery header

    private var header: some View {
        let airline = mainAirline(outbound)
        let fg = Livery.foreground(for: airline)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                AirlineLogo(code: airline, size: 24)
                Text("\(AirlineBrand.name(for: airline)) · \(returnFlight == nil ? "One way" : "Outbound")")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Text(cabin)
                    .font(.footnote)
                    .opacity(0.85)
            }

            HStack(alignment: .bottom) {
                endpoint(code: origin, time: outbound?.departure, dayOffset: 0,
                         caption: "\(city(origin)) · \(outbound?.departure?.date.displayString ?? "")",
                         alignment: .leading, delay: 0)
                Spacer(minLength: 12)
                endpoint(code: destination, time: outbound?.arrival, dayOffset: outbound?.arrivalDayOffset ?? 0,
                         caption: "\(city(destination)) · \(outbound?.arrival?.date.displayString ?? "")",
                         alignment: .trailing, delay: 0.21)
            }
            .padding(.top, 24)
        }
        .foregroundStyle(fg)
        .padding(16)
        .padding(.bottom, 4)
        .background { LiveryView(code: airline, showsLogo: false) }
    }

    private func endpoint(code: String, time: LocalDateTime?, dayOffset: Int, caption: String,
                          alignment: HorizontalAlignment, delay: Double) -> some View {
        VStack(alignment: alignment, spacing: 8) {
            SplitFlapText(text: code, size: 34, style: .onColor, replay: replay, delay: 0.15 + delay)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(time?.timeString ?? "")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                if dayOffset > 0 {
                    Text("+\(dayOffset)").font(.caption.weight(.medium)).opacity(0.8)
                }
            }
            Text(caption)
                .font(.caption)
                .opacity(0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    // MARK: Paper

    private var paper: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let outbound { route(outbound) }
            if let outbound { fields(outbound) }

            Rectangle().fill(Theme.paperHairline).frame(height: 1)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(returnFlight == nil ? "One way" : "Round trip") · \(travelers)")
                        .font(.caption)
                        .foregroundStyle(Theme.paperSecondary)
                    Text(Format.price(total?.price, currency: total?.currency ?? query.currency))
                        .font(.system(size: min(priceSize, 60), weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let each = Format.perPerson(total?.price, travelers: query.passengers.total,
                                                   currency: total?.currency ?? query.currency) {
                        Text(each)
                            .font(.caption)
                            .foregroundStyle(Theme.paperSecondary)
                    }
                }
                Spacer()
                if let priceChange {
                    Text((priceChange > 0 ? "▲ " : "▼ ")
                         + Format.price(abs(priceChange), currency: total?.currency ?? query.currency)
                         + " since saved")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(priceChange > 0 ? Theme.paperPriceUp : Theme.paperPriceDown)
                        .padding(.bottom, 4)
                }
            }
        }
        .padding(16)
        .padding(.bottom, returnFlight == nil ? 4 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper)
    }

    private func route(_ flight: Flight) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.ink).frame(width: 6, height: 6)
            Rectangle().fill(Theme.paperRule).frame(height: 1.5)
            routeLabel(flight)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .fixedSize()
            Rectangle().fill(Theme.paperRule).frame(height: 1.5)
            Image(systemName: "airplane")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stopsLabel(flight))
    }

    private func routeLabel(_ flight: Flight) -> Text {
        let base = Text(stopsLabel(flight)).foregroundStyle(Theme.ink)
        guard flight.stops == 1, let verdict = LayoverVerdict.check(flight).first else { return base }
        let flag = verdict.redFlag.map { " · \($0)" } ?? ""
        let color = verdict.level == .tight || verdict.redFlag != nil ? Color(hex: 0xB45309)
            : verdict.level == .comfortable ? Theme.paperPriceDown : Theme.paperSecondary
        return Text("\(base)\(Text(" · \(verdict.label)\(flag)").foregroundStyle(color))")
    }

    private func stopsLabel(_ flight: Flight) -> String {
        switch flight.stops {
        case 0: return "Nonstop"
        case 1:
            let l = flight.layovers.first
            return [l?.airport, l.map { Format.duration($0.durationMinutes) }].compactMap { $0 }.joined(separator: " · ")
        default: return "\(flight.stops) stops · \(flight.layovers.map(\.airport).joined(separator: ", "))"
        }
    }

    private func fields(_ flight: Flight) -> some View {
        let numbers = flight.legs.map(\.displayFlightNumber)
        let flightsValue = numbers.count > 2 ? "\(numbers[0]) +\(numbers.count - 1)" : numbers.joined(separator: " · ")
        var seen = Set<String>()
        let aircraft = flight.legs.compactMap { $0.aircraft.map(shortAircraft) }.filter { seen.insert($0).inserted }
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                field("Duration", Format.duration(flight.durationMinutes))
                field("Flights", flightsValue)
                field("Aircraft", aircraft.isEmpty ? "—" : aircraft.prefix(2).joined(separator: " · "), trailing: true)
                    .gridColumnAlignment(.trailing)
            }
        }
    }

    private func shortAircraft(_ name: String) -> String {
        var s = name
        for prefix in ["Airbus ", "Boeing ", "Embraer ", "Bombardier ", "Canadair "] where s.hasPrefix(prefix) {
            s.removeFirst(prefix.count)
        }
        return s
    }

    private func field(_ label: String, _ value: String, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(Theme.paperSecondary)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: Return stub

    private func stub(_ flight: Flight) -> some View {
        let airline = mainAirline(flight)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                AirlineLogo(code: airline, size: 22)
                Text("\(AirlineBrand.name(for: airline)) · Return")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Text(flight.departure?.date.displayString ?? "")
                    .font(.footnote)
                    .opacity(0.85)
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(flight.origin ?? "").font(.system(size: min(codeSize, 39), weight: .semibold)).tracking(1)
                    Text(flight.departure?.timeString ?? "").font(.footnote).monospacedDigit().opacity(0.9)
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(Format.duration(flight.durationMinutes))
                    Text(Format.stopsShort(flight))
                }
                .font(.caption)
                .opacity(0.9)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(flight.destination ?? "").font(.system(size: min(codeSize, 39), weight: .semibold)).tracking(1)
                    HStack(spacing: 4) {
                        Text(flight.arrival?.timeString ?? "")
                        if flight.arrivalDayOffset > 0 { Text("+\(flight.arrivalDayOffset)").font(.caption2) }
                    }
                    .font(.footnote)
                    .monospacedDigit()
                    .opacity(0.9)
                }
            }
        }
        .foregroundStyle(Livery.foreground(for: airline))
        .padding(16)
        .padding(.bottom, onTear == nil ? 4 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if onTear != nil {
                Text("Pull down to tear and book")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Livery.foreground(for: airline).opacity(0.7))
                    .padding(.bottom, 8)
            }
        }
        .background { LiveryView(code: airline, showsLogo: false) }
    }
}

// MARK: - Good to know

/// Plain facts worked out from the flights.
struct TripFacts {
    private(set) var rows: [(String, String)] = []

    init(flights: [Flight], cabin: CabinClass = .economy) {
        guard let out = flights.first else { return }
        for (index, flight) in flights.enumerated() {
            let leg = flights.count > 1 ? (index == 0 ? "Outbound" : "Return") : nil
            for v in LayoverVerdict.check(flight) {
                let title = leg.map { "\($0) layover, \(v.airport)" } ?? "Layover in \(v.airport)"
                rows.append((title, "\(Format.duration(v.minutes)) · \(v.label)"))
                if v.changeOfAirport {
                    rows.append(("Airport change", "Different airport for your next flight. Allow time to cross town"))
                } else if v.selfTransfer {
                    rows.append(("Self-transfer at \(v.airport)", "Separate tickets: collect bags and check in again"))
                }
            }
        }
        if BasicEconomy.mayApply(to: flights, cabin: cabin) {
            rows.append(("Fare type", "May be basic economy. Check before booking"))
        }
        if let miles = ChartRoute(flights: flights).miles {
            rows.append(("Distance", "\(Int(miles.rounded()).formatted()) mi"))
        }
        if out.legs.contains(where: { $0.overnight }) {
            rows.append(("Overnight flight", "Leaves \(out.departure?.timeString ?? "")"))
        }
        if out.arrivalDayOffset > 0 {
            rows.append(("Arrives", out.arrivalDayOffset == 1 ? "Next day, local time" : "\(out.arrivalDayOffset) days later, local time"))
        }
        if let dep = out.departure, let arr = out.arrival {
            // Wall-clock difference minus time in the air = time zone change.
            let wall = dep.date.days(until: arr.date) * 1440 + arr.minuteOfDay - dep.minuteOfDay
            let diff = wall - out.durationMinutes
            if abs(diff) >= 30 {
                let hours = Double(abs(diff)) / 60
                let text = hours == hours.rounded() ? String(Int(hours)) : String(format: "%.1f", hours)
                rows.append(("Time difference", "\(diff > 0 ? "+" : "−")\(text) hours"))
            }
        }
        if let legroom = out.legs.compactMap({ $0.legroom }).first {
            rows.append(("Legroom", legroom))
        }
        if flights.count > 1, let back = flights.last {
            rows.append(("Time there", nightsText(out, back)))
        }
    }

    private func nightsText(_ out: Flight, _ back: Flight) -> String {
        guard let arrive = out.arrival?.date, let leave = back.departure?.date else { return "" }
        let nights = arrive.days(until: leave)
        return nights == 1 ? "1 night" : "\(nights) nights"
    }
}

// MARK: - Timeline

private struct TimelineNode: Identifiable {
    enum Kind { case start, connection, end }

    let id: Int
    let time: LocalDateTime
    let title: String
    let detail: String?
    let layover: Layover?
    let kind: Kind
}

private struct FlightTimelineCard: View {
    let label: String
    let flight: Flight
    @State private var expanded: Bool

    init(label: String, flight: Flight, startExpanded: Bool) {
        self.label = label
        self.flight = flight
        _expanded = State(initialValue: startExpanded)
    }

    private func place(_ code: String, fallback: String?) -> String {
        "\(code) · \(Directory.airport(code)?.city ?? fallback ?? "")"
    }

    private func legDetail(_ leg: FlightLeg) -> String {
        let airline = Directory.airline(leg.airlineCode)?.name ?? leg.airlineCode
        let parts: [String?] = ["\(airline) \(leg.displayFlightNumber)", Format.duration(leg.durationMinutes), leg.aircraft]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private var nodes: [TimelineNode] {
        let legs = flight.legs
        guard let first = legs.first, let last = legs.last else { return [] }
        var nodes = [TimelineNode(
            id: 0, time: first.departure,
            title: place(first.departureAirport, fallback: first.departureAirportName),
            detail: legDetail(first), layover: nil, kind: .start
        )]
        for i in legs.indices.dropFirst() {
            let leg = legs[i]
            nodes.append(TimelineNode(
                id: i,
                time: legs[i - 1].arrival,
                title: place(leg.departureAirport, fallback: leg.departureAirportName),
                detail: "\(leg.departure.timeString) · \(legDetail(leg))",
                layover: i - 1 < flight.layovers.count ? flight.layovers[i - 1] : nil,
                kind: .connection
            ))
        }
        nodes.append(TimelineNode(
            id: legs.count, time: last.arrival,
            title: place(last.arrivalAirport, fallback: last.arrivalAirportName),
            detail: nil, layover: nil, kind: .end
        ))
        return nodes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(Theme.spring) { expanded.toggle() }
            } label: {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(label) · \(flight.departure?.date.displayString ?? "")")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.secondary)
                        if !expanded {
                            Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "") · \(Format.stopsShort(flight))")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(Format.airlines(flight))
                                .font(.caption)
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    Spacer()
                    Text(Format.duration(flight.durationMinutes))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .padding(.top, 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(nodes) { node in
                        row(node, isLast: node.kind == .end)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(Theme.cardPadding)
        .card(radius: Theme.Radius.tile)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .sensoryFeedback(.selection, trigger: expanded)
    }

    private func row(_ node: TimelineNode, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(node.time.timeString)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(width: 68, alignment: .leading)

            VStack(spacing: 0) {
                dot(node.kind).padding(.top, 5)
                if !isLast {
                    Rectangle().fill(Theme.raised).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            .frame(width: 12)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(node.title).font(.subheadline.weight(.medium))
                    if node.kind == .end, flight.arrivalDayOffset > 0 {
                        Text("+\(flight.arrivalDayOffset)").font(.caption2.weight(.medium)).foregroundStyle(Theme.secondary)
                    }
                }
                if let layover = node.layover {
                    layoverChip(layover)
                }
                if let detail = node.detail {
                    Text(detail).font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            .padding(.bottom, isLast ? 0 : 16)

            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func dot(_ kind: TimelineNode.Kind) -> some View {
        switch kind {
        case .start: Circle().fill(Color.primary).frame(width: 8, height: 8)
        case .connection: Circle().strokeBorder(Theme.secondary, lineWidth: 2).frame(width: 8, height: 8)
        case .end: Circle().fill(Color.primary).frame(width: 8, height: 8)
        }
    }

    private func layoverChip(_ layover: Layover) -> some View {
        var notes: [String] = ["\(Format.duration(layover.durationMinutes)) layover"]
        if layover.durationMinutes < 45 { notes.append("tight") }
        if layover.overnight { notes.append("overnight") }
        if layover.changeOfAirport { notes.append("change airports") }
        let flagged = notes.count > 1
        return Text(notes.joined(separator: " · "))
            .font(.caption2.weight(.medium))
            .foregroundStyle(flagged ? Theme.warning : Theme.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(flagged ? Theme.warningSoft : Theme.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// The saved trip's price at every check, with its low and high.
private struct PriceHistoryCard: View {
    let trip: SavedTrip

    private var points: [PricePoint] { trip.history }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Price history").font(.subheadline.weight(.semibold))
                Spacer()
                if let change = trip.priceChange {
                    Text("\(change < 0 ? "▼" : "▲") \(Format.price(abs(change), currency: trip.currency)) since saved")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(change < 0 ? Theme.priceDown : Theme.priceUp)
                }
            }

            if points.count >= 2 {
                chart.frame(height: 110)
                HStack {
                    stat("Low", points.map(\.price).min())
                    Spacer()
                    stat("High", points.map(\.price).max())
                    Spacer()
                    Text("\(points.count) checks")
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                }
            } else {
                Text(trip.isBooked
                     ? "Prices stop being checked once a trip is booked."
                     : "The price is checked a few times a day; the chart builds from there.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .padding(Theme.cardPadding)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var chart: some View {
        let prices = points.map(\.price)
        let low = prices.min() ?? 0, high = prices.max() ?? 0
        let pad = max((high - low) * 0.2, 5)
        return Chart {
            ForEach(points, id: \.date) { p in
                AreaMark(x: .value("Checked", p.date),
                         yStart: .value("Floor", low - pad),
                         yEnd: .value("Price", p.price))
                    .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.25), .clear],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.stepEnd)
                LineMark(x: .value("Checked", p.date), y: .value("Price", p.price))
                    .foregroundStyle(Theme.accent)
                    .interpolationMethod(.stepEnd)
            }
            if let last = points.last {
                PointMark(x: .value("Checked", last.date), y: .value("Price", last.price))
                    .foregroundStyle(Theme.accent)
                    .symbolSize(40)
            }
            if let target = trip.targetPrice {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(Theme.priceDown.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartYScale(domain: (min(low, trip.targetPrice ?? low) - pad)...(high + pad))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                // All checks on one day: label by time, or every label reads "Dec 10".
                if sameDay {
                    AxisValueLabel(format: .dateTime.hour().minute())
                } else {
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.hairline)
                if let v = value.as(Double.self) {
                    AxisValueLabel(Format.price(v, currency: trip.currency))
                }
            }
        }
    }

    private var sameDay: Bool {
        guard let first = points.first?.date, let last = points.last?.date else { return true }
        return Calendar.current.isDate(first, inSameDayAs: last)
    }

    private func stat(_ label: String, _ value: Double?) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(Theme.secondary)
            Text(value.map { Format.price($0, currency: trip.currency) } ?? "—").monospacedDigit()
        }
        .font(.caption)
    }
}
