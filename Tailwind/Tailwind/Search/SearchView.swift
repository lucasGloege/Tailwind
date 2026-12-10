import FlightKit
import SwiftUI

/// The search screen: a ticket you fill in, then your saved trips and recent
/// searches.
struct SearchView: View {
    @Bindable var model: SearchModel
    @Binding var path: [Route]
    @Environment(LibraryStore.self) private var library
    @Environment(UserPrefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.mapStage) private var stage
    @Environment(\.requestPanelDetent) private var requestPanel
    @Environment(\.inMapColumn) private var inColumn

    /// Two columns on wide screens (iPhone Duo open).
    private var isWide: Bool { hSize == .regular }

    @State private var picking: AirportField?
    @State private var editingDate: DateField?
    @State private var showOptions = false
    @State private var showTravelers = false
    @State private var swapTurns = 0.0
    @State private var confirmClearRecents = false
    /// Opens the return date right after the departure is picked.
    @State private var nextDate: DateField?

    enum AirportField: String, Identifiable {
        case origin, destination
        var id: String { rawValue }
    }

    enum DateField: String, Identifiable {
        case depart, returning
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            if isWide {
                HStack(alignment: .top, spacing: Theme.columnGap) {
                    composer.frame(maxWidth: .infinity)
                    board
                        .padding(.top, 56)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    composer
                    // Always there, just below the fold at the low height,
                    // so pulling the panel up reveals it as you drag
                    // (it used to pop in only once the panel snapped).
                    board.padding(.top, 8)
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.bottom, 32)
            }
        }
        .scrollIndicators(.hidden)
        .panelScrollHandoff()
        .screenBackground()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onChange(of: model.departDate) { model.departDateChanged() }
        .onAppear {
            stage?.show(nil)
            updateMap()
        }
        .onChange(of: model.from) { updateMap() }
        .onChange(of: model.to) {
            updateMap()
            // "Where to?" sits low over the map; a trip gets more room.
            requestPanel(model.to == nil ? .low : .medium)
        }
        .sheet(item: $picking) { field in
            AirportPicker(title: field == .origin ? "Flying from" : "Flying to",
                          home: field == .origin ? AirportChoice.home(prefs.settings.homeAirports) : nil) { choice in
                withAnimation(Theme.spring) {
                    if field == .origin { model.from = choice } else { model.to = choice }
                }
            }
            .columnSheet(inColumn)
        }
        .sheet(item: $editingDate, onDismiss: {
            if let next = nextDate {
                nextDate = nil
                editingDate = next
            }
        }) { field in
            DateSheet(
                title: field == .depart ? "Leave" : "Come back",
                date: field == .depart ? $model.departDate : $model.returnDate,
                earliest: field == .depart ? Calendar.current.startOfDay(for: .now) : model.departDate
            ) {
                withAnimation(Theme.spring) {
                    if field == .depart {
                        model.departPicked = true
                        if model.isRoundTrip && !model.returnPicked { nextDate = .returning }
                    } else {
                        model.returnPicked = true
                    }
                }
            }
            .columnSheet(inColumn)
        }
        .sheet(isPresented: $showOptions) {
            SearchOptionsSheet(model: model)
                .columnSheet(inColumn)
        }
        .sheet(isPresented: $showTravelers) {
            TravelersSheet(passengers: $model.passengers, cabin: $model.cabin)
                .columnSheet(inColumn)
        }
    }

    /// One step at a time: where to, then when, then search.
    private var composer: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.to == nil {
                question
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                ticket
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                if model.datesReady {
                    readyControls
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    whenStep
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .padding(.top, 4)
        .animation(Theme.spring, value: model.to)
        .animation(Theme.spring, value: model.datesReady)
    }

    // MARK: Step 1: Where to?

    private var question: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { picking = .destination } label: {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    Text("Where to?")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(height: 56)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .accessibilityLabel("Where to?")

            Button { picking = .origin } label: {
                HStack(spacing: 6) {
                    Text("From").foregroundStyle(Theme.secondary)
                    Text(model.from?.codesText ?? "Choose airport").fontWeight(.semibold)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                }
                .font(.subheadline)
                .padding(.horizontal, 4)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .accessibilityLabel("Flying from \(model.from?.codes.joined(separator: ", ") ?? "not set")")

        }
    }

    // MARK: Step 2: When?

    private var whenStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("When?").font(.title3.weight(.semibold))
                Spacer()
                tripTypeMenu
            }
            HStack(spacing: 10) {
                whenButton(label: "Leave",
                           value: model.departPicked ? Self.day(model.departDate) : "Pick a date",
                           active: !model.departPicked) { editingDate = .depart }
                if model.isRoundTrip {
                    whenButton(label: "Come back",
                               value: model.returnPicked ? Self.day(model.returnDate) : "Pick a date",
                               active: model.departPicked && !model.returnPicked) {
                        editingDate = model.departPicked ? .returning : .depart
                    }
                    .opacity(model.departPicked ? 1 : 0.55)
                }
            }
        }
    }

    private func whenButton(label: String, value: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(active ? Theme.accent : Theme.secondary)
                Text(value).font(.headline).foregroundStyle(.primary)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .frame(height: 64)
            .background(active ? Theme.accentSoft : Theme.card,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(active ? Theme.accent : Theme.hairline, lineWidth: active ? 1.5 : 1))
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    private var tripTypeMenu: some View {
        Menu {
            Picker("Trip", selection: $model.isRoundTrip.animation(Theme.spring)) {
                Text("Round trip").tag(true)
                Text("One way").tag(false)
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.isRoundTrip ? "Round trip" : "One way")
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.secondary)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .sensoryFeedback(.selection, trigger: model.isRoundTrip)
    }

    // MARK: Step 3: Search

    private var readyControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                Button { showTravelers = true } label: {
                    Text("\(model.passengers.total) \(model.passengers.total == 1 ? "traveler" : "travelers") · \(model.cabin.title)")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("\(model.passengers.summary), \(model.cabin.title)")
                Text(" · ").foregroundStyle(Theme.tertiary)
                tripTypeMenu.foregroundStyle(.primary)
                Spacer(minLength: 8)
                Button { showOptions = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(customOptions ? Theme.accent : Theme.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Stops, times and nearby airports")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .buttonStyle(PressableStyle(scale: 0.98))

            Button("Search flights") { runSearch() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canSearch)
        }
    }

    private var customOptions: Bool {
        !model.outboundWindow.isEmpty || (model.isRoundTrip && !model.returnWindow.isEmpty) || !model.includeNearby
            || model.nonstopOnly
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private func updateMap() {
        stage?.setTicket(from: model.from?.airports ?? [], to: model.to?.airports ?? [])
    }

    // MARK: Ticket

    /// Your airlines' colors across the top of the ticket.
    private var stripeCodes: [String] {
        var seen = Set<String>()
        return prefs.settings.favoriteAirlines.filter { seen.insert($0).inserted }.prefix(4).map { $0 }
    }

    private var ticket: some View {
        VStack(spacing: 0) {
            LiveryStripe(codes: stripeCodes)

            airportRow(label: "From", choice: model.from) { picking = .origin }
                .padding(.top, 4)

            ZStack(alignment: .trailing) {
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 60)
                Button {
                    withAnimation(Theme.spring) {
                        model.swap()
                        swapTurns += 180
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .background(Theme.raised, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                        .rotationEffect(.degrees(swapTurns))
                }
                .buttonStyle(PressableStyle(scale: 0.94))
                .accessibilityLabel("Swap airports")
                .sensoryFeedback(.impact(weight: .light), trigger: swapTurns)
                .padding(.trailing, Theme.cardPadding)
            }
            .frame(height: 1)
            .zIndex(1)

            airportRow(label: "To", choice: model.to) { picking = .destination }

            if model.datesReady {
                TicketTear()

                HStack(alignment: .top, spacing: 8) {
                    dateCell(label: "Depart", value: model.departDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                             alignment: .leading) { editingDate = .depart }
                    if model.isRoundTrip {
                        dateCell(label: "Return", value: model.returnDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                                 alignment: .leading) { editingDate = .returning }
                    } else {
                        dateCell(label: "Return", value: "One way", muted: true, alignment: .leading) {
                            withAnimation(Theme.spring) { model.isRoundTrip = true }
                        }
                    }
                }
                .padding(.horizontal, Theme.cardPadding)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
        }
        .background(Color(hex: 0x141418), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func airportRow(label: String, choice: AirportChoice?, action: @escaping () -> Void) -> some View {
        let airport = choice?.main
        return Button(action: action) {
            HStack(spacing: 12) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 32, alignment: .leading)
                SplitFlapText(text: airport?.code ?? "···", size: 30, style: .ticket)
                    .opacity(airport == nil ? 0.5 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice?.title ?? "Choose airport")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    if let subtitle = choice?.subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 48)
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.99))
        .accessibilityLabel("\(label): \(choice?.airports.map(\.name).joined(separator: ", ") ?? "choose airport")")
    }

    private func dateCell(label: String, value: String, muted: Bool = false, alignment: HorizontalAlignment,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: alignment, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                Text(value)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(muted ? Theme.tertiary : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    // MARK: Board

    private var boardRows: [RecentSavedList.Row] {
        var rows: [RecentSavedList.Row] = []
        var routes = Set<String>()
        for trip in library.upcoming.prefix(4) {
            let status: (String, Color)
            if trip.unavailable {
                status = ("Gone", Theme.tertiary)
            } else if let change = trip.priceChange {
                status = ((change > 0 ? "▲ " : "▼ ") + Format.price(abs(change), currency: trip.currency),
                          change > 0 ? Theme.priceUp : Theme.priceDown)
            } else {
                status = ("Saved", Theme.secondary)
            }
            routes.insert("\(trip.origin)-\(trip.destination)-\(trip.departureDate?.iso ?? "")")
            let outbound = trip.flights.first
            rows.append(RecentSavedList.Row(
                id: trip.id.uuidString,
                airline: trip.mainAirline,
                origin: trip.origin,
                destination: trip.destination,
                dates: Self.dates(trip.departureDate, trip.returnDate),
                flightNumber: outbound?.legs.first?.displayFlightNumber,
                departure: outbound?.departure?.timeString,
                arrival: outbound?.arrival?.timeString,
                dayOffset: outbound?.arrivalDayOffset ?? 0,
                fare: Format.price(trip.currentPrice, currency: trip.currency),
                status: status.0,
                statusColor: status.1,
                open: { path.append(.summary(trip.query, trip.flights)) },
                remove: nil,
                zoomID: trip.flights.last?.id
            ))
        }
        for (i, recent) in library.recents.enumerated() where rows.count < 6 {
            let key = "\(recent.origin)-\(recent.destination)-\(recent.departure.iso)"
            guard !routes.contains(key) else { continue }
            routes.insert(key)
            rows.append(RecentSavedList.Row(
                id: recent.id,
                airline: nil,
                origin: recent.origin,
                destination: recent.destination,
                dates: Self.dates(recent.departure, recent.returnDate),
                detail: recent.returnDate == nil ? "One way" : "Round trip",
                fare: "",
                status: recent.departure < LocalDate(Date()) ? "Past" : "Recent",
                statusColor: Theme.tertiary,
                open: { apply(recent) },
                remove: { withAnimation(Theme.spring) { library.removeRecents(at: IndexSet(integer: i)) } }
            ))
        }
        return rows
    }

    private static func dates(_ depart: LocalDate?, _ ret: LocalDate?) -> String {
        guard let depart else { return "" }
        if let ret { return "\(depart.shortString) – \(ret.shortString)" }
        return "\(depart.shortString) · One way"
    }

    private var checkedNote: String? {
        guard let last = library.upcoming.compactMap(\.lastChecked).max() else { return nil }
        return "Prices checked \(last.formatted(date: .omitted, time: .shortened))"
    }

    private var board: some View {
        VStack(alignment: .leading, spacing: 0) {
            ListSectionHeader(title: "Recent and saved", note: checkedNote,
                              actionTitle: library.recents.isEmpty ? nil : "Clear",
                              action: { confirmClearRecents = true })
            RecentSavedList(rows: boardRows)
        }
        .confirmationDialog("Clear recent searches?", isPresented: $confirmClearRecents, titleVisibility: .visible) {
            Button("Clear Recents", role: .destructive) {
                withAnimation(Theme.spring) { library.clearRecents() }
            }
        } message: {
            Text("Saved trips stay.")
        }
    }

    // MARK: Actions

    private func runSearch() {
        guard let query = model.query else { return }
        library.addRecent(RecentSearch(
            origin: query.origins.first ?? "",
            destination: query.destinations.first ?? "",
            departure: query.departureDate,
            returnDate: query.returnDate,
            origins: query.origins,
            destinations: query.destinations
        ))
        path.append(.outbound(query, includeNearby: model.includeNearby))
    }

    /// Fill the ticket from a recent search. Dates in the past are left as they are.
    private func apply(_ recent: RecentSearch) {
        withAnimation(Theme.spring) {
            let home = prefs.settings.homeAirports
            model.from = AirportChoice.saved(recent.origins ?? [recent.origin], home: home)
            model.to = AirportChoice.saved(recent.destinations ?? [recent.destination], home: home)
            model.isRoundTrip = recent.returnDate != nil
            // Past dates are left for you to pick again.
            let upcoming = recent.departure >= LocalDate(Date())
            if upcoming {
                model.departDate = recent.departure.localNoon
                if let r = recent.returnDate { model.returnDate = r.localNoon }
            }
            model.departPicked = upcoming
            model.returnPicked = upcoming
        }
    }
}

/// Stops, times and nearby airports in one sheet.
private struct SearchOptionsSheet: View {
    @Bindable var model: SearchModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Nonstop only", isOn: $model.nonstopOnly)
                } footer: {
                    Text(model.isRoundTrip ? "Both ways, including flights from nearby airports" : "Including flights from nearby airports")
                }

                Section {
                    NavigationLink {
                        TimeWindowEditor(title: model.isRoundTrip ? "Outbound times" : "Flight times",
                                         window: $model.outboundWindow)
                    } label: {
                        LabeledContent(model.isRoundTrip ? "Outbound" : "Flight",
                                       value: TimeWindowText.summary(model.outboundWindow))
                    }
                    if model.isRoundTrip {
                        NavigationLink {
                            TimeWindowEditor(title: "Return times", window: $model.returnWindow)
                        } label: {
                            LabeledContent("Return", value: TimeWindowText.summary(model.returnWindow))
                        }
                    }
                } header: {
                    Text("Times")
                }

                Section {
                    Toggle("Check nearby airports", isOn: $model.includeNearby)
                } footer: {
                    Text("Also looks at major airports within about 75 miles of either end")
                }
            }
            .navigationTitle("Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Graphical calendar in a half-height sheet.
private struct DateSheet: View {
    let title: String
    @Binding var date: Date
    let earliest: Date
    /// Called when a date is chosen (tapped, or Done on the one shown).
    var onPick: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker(title, selection: $date, in: earliest..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(.horizontal)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { onPick(); dismiss() }
                    }
                }
                .onChange(of: date) { onPick(); dismiss() }
        }
        .presentationDetents([.height(468)])
    }
}

private extension View {
    /// On iPhone Duo open, sheets came up 650 points wide and centered
    /// across the fold, the calendar's middle column right on the crease.
    /// From the side column they come up the width of the left page and
    /// sit on it, next to the ticket they edit. They're opaque there: the
    /// glass showed the orange Search flights button glowing through from
    /// right underneath. Elsewhere, unchanged.
    @ViewBuilder
    func columnSheet(_ inColumn: Bool) -> some View {
        if inColumn {
            frame(idealWidth: 440)
                .presentationSizing(.form.fitted(horizontal: true, vertical: false))
                .presentationPlacement(.leading)
                .presentationBackground(Theme.card)
        } else {
            self
        }
    }
}
