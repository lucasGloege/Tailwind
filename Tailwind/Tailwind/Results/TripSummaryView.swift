import FlightKit
import SwiftUI

/// The chosen itinerary: boarding-pass header, a timeline per flight, Book.
struct TripSummaryView: View {
    let query: FlightQuery
    /// One flight for one-way; outbound + return for round trip.
    let flights: [Flight]

    @Environment(\.openURL) private var openURL
    @Environment(LibraryStore.self) private var library

    private var isSaved: Bool { library.isSaved(flights) }
    private var savedTrip: SavedTrip? {
        let key = SavedTrip.key(flights)
        return library.trips.first { $0.key == key }
    }

    /// The last pick carries the trip total (return prices are round-trip totals).
    private var total: Flight? { flights.last }

    /// Shown inside another screen (the right pane on iPhone Duo): no
    /// navigation chrome; Save and Book sit inline.
    var embedded = false

    var body: some View {
        if embedded {
            ScrollView {
                VStack(spacing: 12) {
                    details
                    HStack(spacing: 8) {
                        saveButton
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                        bookButton
                    }
                    .padding(.top, 4)
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        } else {
            ScrollView {
                details
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                    .readableWidth()
            }
            .scrollIndicators(.hidden)
            .screenBackground()
            .safeAreaInset(edge: .bottom) {
                bookButton
                    .padding(.horizontal, Theme.screenPadding)
                    .readableWidth()
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    .background {
                        LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .center)
                            .ignoresSafeArea()
                    }
            }
            .navigationTitle("Your trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { saveButton }
            }
        }
    }

    private var details: some View {
        VStack(spacing: 12) {
            BoardingPass(query: query, flights: flights, total: total, priceChange: savedTrip?.priceChange)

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
            withAnimation(Theme.spring) { library.toggle(query: query, flights: flights) }
        }
        .tint(isSaved ? Theme.accent : .primary)
        .contentTransition(.symbolEffect(.replace))
        .sensoryFeedback(.success, trigger: isSaved)
    }

    private var bookButton: some View {
        Button {
            openURL(flightClient.bookingURL(for: flights, query: query))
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

    @State private var replay = 0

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
        let n = query.passengers.total
        return n == 1 ? "1 traveler" : "\(n) travelers"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            paper
            if let returnFlight {
                TicketTear(notch: Theme.background, stroke: Theme.paperRule)
                    .background(Theme.paper)
                stub(returnFlight)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { replay += 1 }
        .sensoryFeedback(.impact(weight: .light), trigger: replay)
        .accessibilityElement(children: .contain)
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
                        .font(.system(size: 40, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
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
            Text(stopsLabel(flight))
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.ink)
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
                    Text(flight.origin ?? "").font(.system(size: 26, weight: .semibold)).tracking(1)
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
                    Text(flight.destination ?? "").font(.system(size: 26, weight: .semibold)).tracking(1)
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
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { LiveryView(code: airline, showsLogo: false) }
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
