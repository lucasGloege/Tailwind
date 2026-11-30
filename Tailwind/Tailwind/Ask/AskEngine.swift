import FlightKit
import Foundation
import Observation

/// One bubble in the Ask conversation.
struct AskMessage: Identifiable {
    enum Role { case user, assistant }
    enum Attachment {
        case none
        /// How Ask understood the request, as chips.
        case plan([String])
        /// Real flights, tappable and saveable.
        case options([TripOption])
        /// A price picture for a destination.
        case ballpark(Ballpark, destination: String)
        /// A trip that was just saved.
        case saved(TripOption)
    }

    let id = UUID()
    var role: Role
    var text: String
    var attachment: Attachment = .none
}

/// Runs the Ask conversation: understand → plan → search → answer.
@Observable
final class AskEngine {
    static let shared = AskEngine()

    private(set) var messages: [AskMessage] = []
    private(set) var isWorking = false
    /// Searches done / total while Ask is searching.
    private(set) var progress: (done: Int, total: Int)?
    /// Set when Ask wants to show a trip's details.
    var openRequest: TripOption?

    private var plan: TripPlan?
    private var lastOptions: [TripOption] = []

    private var prefs: UserSettings { UserPrefs.shared.settings }

    func reset() {
        messages = []
        plan = nil
        lastOptions = []
        progress = nil
    }

    func send(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWorking else { return }
        messages.append(AskMessage(role: .user, text: text))
        isWorking = true
        defer {
            isWorking = false
            progress = nil
        }

        guard AskAI.isAvailable else {
            say(AskAI.unavailableReason ?? "Apple Intelligence isn't available right now.")
            return
        }

        let next: TripPlan
        do {
            next = try await AskAI.plan(
                message: text,
                current: plan,
                options: lastOptions.map(describe),
                homeAirports: prefs.homeAirports
            )
        } catch {
            say("Sorry, I didn't catch that. Try something like \"4 days in Raleigh in January\".")
            return
        }

        switch next.intent {
        case .saveOption, .openOption:
            let index = next.optionNumber - 1
            let option = lastOptions.indices.contains(index) ? lastOptions[index]
                : (lastOptions.count == 1 ? lastOptions[0] : nil)
            guard let option else {
                say(lastOptions.isEmpty ? "There's nothing to save yet. Tell me where you want to go." : "Which one? Tap Save on the option you want.")
                return
            }
            if next.intent == .saveOption { save(option) } else { openRequest = option }

        case .smallTalk:
            let facts = "Tailwind finds flights on Google Flights. The traveler can ask for flights (\"4 days in Raleigh in January\"), a price ballpark (\"what's Iceland like in March?\"), and Ask can save trips to watch their price."
            say(await AskAI.reply(to: text, facts: facts) ?? "I can find flights or give you a price ballpark. Where are you thinking of going?")

        case .findFlights, .ballpark:
            plan = next
            await run(next, message: text)
        }
    }

    /// Saves exactly as if you'd tapped the star yourself.
    func save(_ option: TripOption) {
        let library = LibraryStore.shared
        if !library.isSaved(option.flights) {
            library.toggle(query: option.query, flights: option.flights)
            SoundFX.chime.play()
            Task { await Notifier.requestPermissionIfNeeded() }
        }
        messages.append(AskMessage(role: .assistant, text: "Saved. It's in Trips, and I'll keep an eye on the price.", attachment: .saved(option)))
    }

    // MARK: Search

    private func run(_ plan: TripPlan, message: String) async {
        guard !plan.destination.isEmpty, let destination = PlaceResolver.resolve(plan.destination) else {
            say(plan.destination.isEmpty ? "Where do you want to go?" : "I couldn't find \"\(plan.destination)\". Try a city, an airport code or a country.")
            return
        }
        let origin = plan.origin.isEmpty ? nil : PlaceResolver.resolve(plan.origin)
        let origins = origin?.codes ?? Array(prefs.homeAirports.prefix(2))
        guard !origins.isEmpty else {
            say("Where are you flying from? Add a home airport in Settings, or tell me (\"from SFO\").")
            return
        }

        // Dates.
        let tomorrow = LocalDate(Date()).adding(days: 1)
        var earliest = LocalDate(plan.earliestDeparture) ?? LocalDate(Date()).adding(days: 14)
        if earliest < tomorrow { earliest = tomorrow }
        var latest = LocalDate(plan.latestDeparture) ?? (plan.earliestDeparture.isEmpty ? earliest.adding(days: 30) : earliest)
        if latest < earliest { latest = earliest }
        if earliest.days(until: latest) > 60 { latest = earliest.adding(days: 60) }

        var nights: ClosedRange<Int>?
        if !plan.oneWay {
            if let back = LocalDate(plan.returnDate), earliest == latest, earliest.days(until: back) > 0 {
                let n = earliest.days(until: back)
                nights = n...n
            } else if plan.minNights > 0 || plan.maxNights > 0 {
                let lo = max(1, min(plan.minNights == 0 ? plan.maxNights : plan.minNights, plan.maxNights == 0 ? plan.minNights : plan.maxNights))
                let hi = max(lo, max(plan.minNights, plan.maxNights))
                nights = lo...min(hi, lo + 10)
            } else {
                nights = 5...7
            }
        }

        // Your schedule.
        var busy: [BusyBlock] = []
        var usedCalendar = false
        let lastDay = latest.adding(days: nights?.upperBound ?? 0)
        if plan.useCalendar || prefs.askUsesCalendar {
            if await CalendarReader.requestAccess() {
                busy = CalendarReader.busyBlocks(from: earliest, to: lastDay, calendarIDs: prefs.askCalendars)
                usedCalendar = true
            }
        }
        let holidays = CalendarReader.holidays(from: earliest, to: lastDay)

        let request = PriceScanner.Request(
            origins: origins,
            destinations: destination.codes,
            earliest: earliest,
            latest: latest,
            nights: nights,
            passengers: Passengers(adults: plan.adults, children: plan.children),
            cabin: plan.cabinClass,
            nonstopOnly: plan.nonstopOnly,
            departAfterMinute: plan.departAfterHour >= 0 ? plan.departAfterHour * 60 : nil,
            arriveBy: LocalDate(plan.arriveBy),
            busy: busy,
            holidays: holidays,
            limit: plan.intent == .ballpark ? 6 : PriceScanner.maxPairs
        )
        let pairs = PriceScanner.datePairs(for: request)
        let originName = origin?.name ?? origins.joined(separator: "/")
        messages.append(AskMessage(role: .assistant, text: "", attachment: .plan(chips(plan, origin: originName, destination: destination.name,
                                                                                         earliest: earliest, latest: latest, nights: nights,
                                                                                         usedCalendar: usedCalendar))))
        guard !pairs.isEmpty else {
            say(usedCalendar ? "Your calendar doesn't leave a gap for that trip. Want to try other dates?" : "Those dates don't work. Try a different range?")
            return
        }

        let results = await PriceScanner.search(request, pairs: pairs) { [weak self] done, total in
            self?.progress = (done, total)
        }
        guard !results.isEmpty, results.contains(where: { !$0.flights.isEmpty }) else {
            say("I couldn't find flights for that. Google may be busy, or there's nothing on those dates. Try again in a moment, or change the dates.")
            return
        }

        let travelers = request.passengers.total
        if plan.intent == .ballpark {
            guard let picture = PriceScanner.ballpark(from: results, currency: "USD") else {
                say("I couldn't get prices for that. Try again in a moment.")
                return
            }
            let facts = ballparkFacts(picture, origin: originName, destination: destination.name, travelers: travelers, oneWay: nights == nil)
            let text = await AskAI.reply(to: message, facts: facts)
                ?? "Fares run about \(Format.price(picture.low, currency: picture.currency))–\(Format.price(picture.high, currency: picture.currency))."
            messages.append(AskMessage(role: .assistant, text: text + " Want me to find specific flights?",
                                       attachment: .ballpark(picture, destination: destination.name)))
            lastOptions = []
        } else {
            progress = nil
            let options = await PriceScanner.options(from: results, preference: prefs.airlinePreference)
            guard !options.isEmpty else {
                say("I found outbound flights but no returns that fit. Try a different stay length?")
                return
            }
            lastOptions = options
            let facts = optionFacts(options, pairs: pairs, searched: results.count, usedCalendar: usedCalendar, travelers: travelers)
            let text = await AskAI.reply(to: message, facts: facts)
                ?? "Here are the cheapest trips I found."
            messages.append(AskMessage(role: .assistant, text: text + " Want me to save one?", attachment: .options(options)))
        }
    }

    private func say(_ text: String) {
        messages.append(AskMessage(role: .assistant, text: text))
    }

    // MARK: Facts for the model

    private func describe(_ option: TripOption) -> String {
        guard let out = option.outbound else { return "" }
        var s = "\(Format.airlines(out)) \(out.origin ?? "")→\(out.destination ?? "") leaving \(out.departure?.date.shortString ?? "") \(out.departure?.timeString ?? "")"
        if let back = option.returnFlight { s += ", back \(back.departure?.date.shortString ?? "")" }
        s += ", \(Format.price(option.total, currency: option.currency))"
        return s
    }

    private func optionFacts(_ options: [TripOption], pairs: [DatePair], searched: Int, usedCalendar: Bool, travelers: Int) -> String {
        var lines = ["Searched \(searched) date combinations just now on Google Flights."]
        if usedCalendar { lines.append("Dates and times were planned around the traveler's calendar.") }
        for (i, o) in options.enumerated() {
            guard let out = o.outbound else { continue }
            var s = "Option \(i + 1): \(Format.airlines(out)), leaves \(out.origin ?? "") \(out.departure?.date.displayString ?? "") at \(out.departure?.timeString ?? ""), "
            s += "\(Format.stopsShort(out)), \(Format.duration(out.durationMinutes))"
            if let back = o.returnFlight {
                s += "; returns \(back.departure?.date.displayString ?? "") at \(back.departure?.timeString ?? ""), \(Format.stopsShort(back))"
            }
            s += "; total \(Format.price(o.total, currency: o.currency))"
            if let each = Format.perPerson(o.total, travelers: travelers, currency: o.currency) { s += " (\(each))" }
            if let note = pairs.first(where: { $0.depart == o.query.departureDate })?.note { s += "; over \(note)" }
            if o.flights.contains(where: { LayoverVerdict.check($0).contains { $0.level == .tight || $0.redFlag != nil } }) {
                s += "; has a tight or tricky connection"
            }
            lines.append(s)
        }
        return lines.joined(separator: "\n")
    }

    private func ballparkFacts(_ b: Ballpark, origin: String, destination: String, travelers: Int, oneWay: Bool) -> String {
        let p = { (v: Double) in Format.price(v, currency: b.currency) }
        var lines = [
            "\(oneWay ? "One-way" : "Round-trip") fares from \(origin) to \(destination), \(travelers == 1 ? "1 traveler" : "\(travelers) travelers, totals"):",
            "Lowest \(p(b.low)), typical \(p(b.median)), highest \(p(b.high)) across \(b.datesChecked) dates checked just now.",
        ]
        var cheapest = "Cheapest dates: leave \(b.cheapestDeparture.displayString)"
        if let back = b.cheapestReturn { cheapest += ", back \(back.displayString)" }
        lines.append(cheapest + ".")
        if let n = b.nonstopLow, let c = b.connectingLow, n > c {
            lines.append("Nonstop from \(p(n)); with stops from \(p(c)).")
        } else if let n = b.nonstopLow {
            lines.append("Nonstop flights from \(p(n)).")
        }
        if !b.airlines.isEmpty {
            lines.append("Cheapest airlines: " + b.airlines.map { "\(AirlineBrand.name(for: $0.code)) \(p($0.price))" }.joined(separator: ", ") + ".")
        }
        lines.append("These are prices right now, not a guarantee.")
        return lines.joined(separator: "\n")
    }

    private func chips(_ plan: TripPlan, origin: String, destination: String, earliest: LocalDate, latest: LocalDate,
                       nights: ClosedRange<Int>?, usedCalendar: Bool) -> [String] {
        var c = ["\(origin) → \(destination)"]
        c.append(earliest == latest ? earliest.displayString : "\(earliest.shortString) – \(latest.shortString)")
        if let n = nights {
            c.append(n.lowerBound == n.upperBound ? "\(n.lowerBound) nights" : "\(n.lowerBound)–\(n.upperBound) nights")
        } else {
            c.append("One way")
        }
        let people = Passengers(adults: plan.adults, children: plan.children)
        if people.total > 1 || plan.cabin != .economy {
            c.append([people.total > 1 ? people.summary : nil, plan.cabin != .economy ? plan.cabinClass.title : nil].compactMap { $0 }.joined(separator: " · "))
        }
        if plan.departAfterHour >= 0 {
            let h = plan.departAfterHour
            c.append("Leave after \(h == 0 ? 12 : (h > 12 ? h - 12 : h)) \(h < 12 ? "AM" : "PM")")
        }
        if let by = LocalDate(plan.arriveBy) { c.append("Arrive by \(by.shortString)") }
        if plan.nonstopOnly { c.append("Nonstop") }
        if usedCalendar { c.append("Around your calendar") }
        if plan.intent == .ballpark { c.append("Ballpark") }
        return c
    }
}

// MARK: - Places

/// Turns "Raleigh", "RDU", "Italy" or "Japan" into airport codes.
enum PlaceResolver {
    struct Place {
        var codes: [String]
        var name: String
    }

    private static let aliases: [String: String] = [
        "usa": "US", "us": "US", "united states": "US", "america": "US",
        "uk": "GB", "england": "GB", "scotland": "GB", "britain": "GB", "great britain": "GB", "united kingdom": "GB",
        "holland": "NL", "the netherlands": "NL", "korea": "KR", "south korea": "KR", "czechia": "CZ",
        "uae": "AE", "dubai": "", "hawaii": "",
    ]

    static func resolve(_ raw: String) -> Place? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()

        // Airport code.
        if text.count == 3, let airport = Directory.airport(text), airport.scheduled {
            return Place(codes: [airport.code], name: airport.city ?? airport.code)
        }
        // Hawaii isn't a country but people say it like one.
        if lower == "hawaii" { return Place(codes: ["HNL", "OGG", "KOA", "LIH"], name: "Hawaii") }

        // Country.
        if let iso = countryCode(lower) {
            let airports = Directory.majorAirports(inCountry: iso)
            if !airports.isEmpty {
                let name = Locale(identifier: "en_US").localizedString(forRegionCode: iso) ?? text
                return Place(codes: airports.map(\.code), name: name)
            }
        }

        // City: every big airport in that city (London → LHR, LGW, …).
        let matches = Directory.searchAirports(text, limit: 12).filter(\.scheduled)
        let sameCity = matches.filter { $0.city?.lowercased() == lower && $0.size == .large }
        if !sameCity.isEmpty {
            return Place(codes: Array(sameCity.prefix(3).map(\.code)), name: sameCity[0].city ?? text)
        }
        if let first = matches.first {
            return Place(codes: [first.code], name: first.city ?? first.code)
        }
        return nil
    }

    private static func countryCode(_ lower: String) -> String? {
        if let alias = aliases[lower] { return alias.isEmpty ? nil : alias }
        let english = Locale(identifier: "en_US")
        for region in Locale.Region.isoRegions where region.identifier.count == 2 {
            if english.localizedString(forRegionCode: region.identifier)?.lowercased() == lower {
                return region.identifier
            }
        }
        return nil
    }
}
