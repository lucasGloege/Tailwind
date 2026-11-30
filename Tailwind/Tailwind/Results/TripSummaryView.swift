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

    /// The last pick carries the trip total (return prices are round-trip totals).
    private var total: Flight? { flights.last }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                BoardingPass(query: query, flights: flights, total: total)

                ForEach(Array(flights.enumerated()), id: \.offset) { index, flight in
                    FlightTimelineCard(
                        label: flights.count > 1 ? (index == 0 ? "Outbound" : "Return") : "Flight",
                        flight: flight,
                        startExpanded: index == 0
                    )
                }

                if flights.contains(where: \.isSeparateTickets) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.warning)
                        Text("Separate tickets. If you miss a connection, the next airline isn't required to rebook you.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .screenBackground()
        .safeAreaInset(edge: .bottom) {
            Button {
                openURL(flightClient.bookingURL(for: flights, query: query))
            } label: {
                HStack(spacing: 6) {
                    Text("Book on Google Flights")
                    Image(systemName: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background {
                LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .center)
                    .ignoresSafeArea()
            }
        }
        .navigationTitle("Your trip")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isSaved ? "Saved" : "Save", systemImage: isSaved ? "star.fill" : "star") {
                    withAnimation(Theme.spring) { library.toggle(query: query, flights: flights) }
                }
                .tint(isSaved ? Theme.star : .primary)
                .symbolEffect(.bounce, value: isSaved)
                .sensoryFeedback(.success, trigger: isSaved)
            }
        }
    }
}

// MARK: - Boarding pass

private struct BoardingPass: View {
    let query: FlightQuery
    let flights: [Flight]
    let total: Flight?

    private var origin: String { flights.first?.origin ?? query.origins.first ?? "" }
    private var destination: String { flights.first?.destination ?? query.destinations.first ?? "" }

    private func city(_ code: String) -> String {
        Directory.airport(code)?.city ?? Directory.airport(code)?.name ?? ""
    }

    private var dates: String {
        let dep = flights.first?.departure?.date.shortString ?? query.departureDate.shortString
        if flights.count > 1, let ret = flights.last?.departure?.date.shortString { return "\(dep) – \(ret)" }
        return dep
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                endpoint(code: origin, alignment: .leading)
                Spacer()
                Image(systemName: "airplane")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Spacer()
                endpoint(code: destination, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .background {
                LinearGradient(colors: [Theme.accent.opacity(0.18), Theme.accent.opacity(0.03)], startPoint: .top, endPoint: .bottom)
            }

            perforation

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(flights.count > 1 ? "Round trip" : "One way")
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                    Text(dates).font(.subheadline.weight(.semibold))
                }
                Spacer()
                Text(Format.price(total?.price, currency: total?.currency ?? query.currency))
                    .font(.title2.bold())
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .card(radius: Theme.Radius.tile)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
    }

    private func endpoint(code: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(code).font(.system(size: 28, weight: .bold)).tracking(-0.5)
            Text(city(code)).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
    }

    /// Dashed tear line with the two half-circle notches.
    private var perforation: some View {
        ZStack {
            DashLine()
                .stroke(Theme.raised, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(height: 1)
                .padding(.horizontal, 14)
            HStack {
                Circle().fill(Theme.background).frame(width: 16, height: 16).offset(x: -8)
                Spacer()
                Circle().fill(Theme.background).frame(width: 16, height: 16).offset(x: 8)
            }
        }
        .frame(height: 16)
    }
}

private struct DashLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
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
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondary)
                        if !expanded {
                            Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "") · \(Format.stopsShort(flight))")
                                .font(.subheadline.weight(.semibold))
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
                        .font(.caption.weight(.bold))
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
        .padding(14)
        .card(radius: Theme.Radius.tile)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .sensoryFeedback(.selection, trigger: expanded)
    }

    private func row(_ node: TimelineNode, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(node.time.timeString)
                .font(.subheadline.weight(.semibold))
                .frame(width: 66, alignment: .leading)

            VStack(spacing: 0) {
                dot(node.kind).padding(.top, 5)
                if !isLast {
                    Rectangle().fill(Theme.raised).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            .frame(width: 12)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(node.title).font(.subheadline.weight(.semibold))
                    if node.kind == .end, flight.arrivalDayOffset > 0 {
                        Text("+\(flight.arrivalDayOffset)").font(.caption2.bold()).foregroundStyle(Theme.accent)
                    }
                }
                if let layover = node.layover {
                    layoverChip(layover)
                }
                if let detail = node.detail {
                    Text(detail).font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            .padding(.bottom, isLast ? 0 : 14)

            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func dot(_ kind: TimelineNode.Kind) -> some View {
        switch kind {
        case .start: Circle().fill(Theme.accent).frame(width: 8, height: 8)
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
            .font(.caption2.weight(.semibold))
            .foregroundStyle(flagged ? Theme.warning : Theme.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(flagged ? Theme.accentSoft : Theme.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
