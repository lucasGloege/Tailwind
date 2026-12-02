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
    /// What TripReader found that the plan has no field for (weekend
    /// departure days, flying home in the evening, a capped stay).
    private var reading = TripReading()
    private var lastOptions: [TripOption] = []

    private var prefs: UserSettings { UserPrefs.shared.settings }

    func reset() {
        messages = []
        plan = nil
        reading = TripReading()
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

        // Hello and thanks need no model and no search.
        if Self.says(#"^\W*(hi|hey|hello|hiya|yo|sup|howdy|good (morning|afternoon|evening))( there)?\b[\s!.?]*$"#, in: text) {
            say("Hi! Tell me where you want to go and roughly when, like \"Tokyo in April\" or \"Denver Jan 9 to 11\", and I'll find flights or a price ballpark.")
            return
        }
        if Self.says(#"^\W*(thanks|thank you|thx|ty|cheers|appreciate it)\b[\w\s!.,]*$"#, in: text), text.count < 40 {
            say("Anytime. Want to look at another trip?")
            return
        }

        guard AskAI.isAvailable else {
            say(AskAI.unavailableReason ?? "Apple Intelligence isn't available right now.")
            return
        }

        var next: TripPlan
        do {
            next = try await AskAI.plan(
                message: text,
                current: plan,
                options: lastOptions.map(describe),
                homeAirports: prefs.homeAirports
            )
        } catch {
            say("Sorry, I didn't catch that. Tell me where you want to go and roughly when.")
            return
        }

        // The model called "Actually make it 2 people" a save. Saving and
        // opening need words that say so; otherwise it's a change to the search.
        if next.intent == .saveOption, !Self.says(#"\b(save|keep|watch|track|star|bookmark|yes|yeah|yep|sure|ok|okay|do it|that one)\b"#, in: text) {
            next.intent = .findFlights
        }
        if next.intent == .openOption, !Self.says(#"\b(show|open|see|details|look at|view|pull up)\b"#, in: text) {
            next.intent = .findFlights
        }

        // "Do I need a visa for Japan?": say what Ask can't do and offer
        // flights, instead of a made-up answer or a search nobody asked for.
        if Self.asksForInfo(text), !TripReader.read(text).hasDates {
            let place = next.destination.isEmpty || !Self.mentions(next.destination, in: text) ? "" : " to \(next.destination)"
            say(Self.notice(for: text) + "Want me to look at flights\(place)? Tell me roughly when.")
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
            let facts = "Tailwind finds flights on Google Flights. Ask can find specific flights, give a price ballpark for a place and month, and save trips so Tailwind watches the price. It only does flights and can't book them; booking happens on Google Flights."
            say(await AskAI.reply(to: text, facts: facts) ?? "I can find flights or give you a price ballpark. Where are you thinking of going?")

        case .findFlights, .ballpark:
            let read = TripReader.read(text)
            let newTrip = plan == nil || (plan?.destination != next.destination && !next.destination.isEmpty)
            let checked = grounded(next, message: text, previous: plan, reading: read)
            if newTrip {
                reading = read
            } else {
                // A follow-up keeps what it doesn't change.
                reading.weekdays = read.weekdays
                if read.returnAfter != nil { reading.returnAfter = read.returnAfter }
                if read.hasDates { reading.holiday = read.holiday }
                reading.cappedFrom = read.cappedFrom
            }
            plan = checked
            await run(checked, message: text)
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
        var plan = plan
        var notice = Self.notice(for: message)
        guard !plan.destination.isEmpty else {
            say(notice + "Where do you want to go? Name a city or a country and roughly when, and I'll look up flights.")
            return
        }
        guard let destination = await PlaceResolver.resolve(plan.destination) else {
            say(notice + "I couldn't find \"\(plan.destination)\" on the map. Try a nearby city, an airport code or a country.")
            return
        }
        let hasDates = !plan.earliestDeparture.isEmpty || !plan.latestDeparture.isEmpty || !plan.returnDate.isEmpty
        if !hasDates && plan.intent == .findFlights {
            say(notice + "When do you want to go to \(destination.name)? A month, a weekend or exact dates all work.")
            return
        }
        let origin = plan.origin.isEmpty ? nil : await PlaceResolver.resolve(plan.origin, nearest: false)
        let origins = origin?.codes ?? Array(prefs.homeAirports.prefix(2))
        guard !origins.isEmpty else {
            say("Where are you flying from? Add a home airport in Settings, or tell me (\"from SFO\").")
            return
        }

        // Somewhere you'd drive to ("Napa" from the Bay Area): its airports
        // are your own, or close enough that a flight makes no sense.
        let flyTo = destination.codes.filter { !origins.contains($0) }
        let closest = origins.compactMap { GeoPoint(Directory.airport($0)) }.flatMap { o in
            destination.codes.compactMap { GeoPoint(Directory.airport($0)) }.map { o.miles(to: $0) }
        }.min()
        if flyTo.isEmpty || (closest ?? .infinity) < 100 {
            let town = destination.name.replacingOccurrences(of: #" \([A-Z]{3}\)$"#, with: "", options: .regularExpression)
            say(notice + "\(town) is a short drive from your airports, so there's nothing worth flying. Want to try somewhere farther?")
            return
        }

        // Dates. The model sometimes uses this year for a month that has
        // already passed ("March" in November); move those to next year.
        let tomorrow = LocalDate(Date()).adding(days: 1)
        let returnDate = Self.upcoming(LocalDate(plan.returnDate))
        var earliest = Self.upcoming(LocalDate(plan.earliestDeparture)) ?? LocalDate(Date()).adding(days: 14)
        if earliest < tomorrow { earliest = tomorrow }
        var latest = Self.upcoming(LocalDate(plan.latestDeparture)) ?? (plan.earliestDeparture.isEmpty ? earliest.adding(days: 30) : earliest)
        if latest < earliest { latest = earliest }
        if earliest.days(until: latest) > 60 { latest = earliest.adding(days: 60) }

        // Airlines sell about 11 months ahead; Google has nothing further out.
        let lastOnSale = LocalDate(Date()).adding(days: 330)
        if earliest > lastOnSale {
            say(notice + "Flights for \(earliest.displayString) aren't on sale yet; airlines sell about 11 months ahead. Want to look at something before \(lastOnSale.shortString)?")
            return
        }
        if latest > lastOnSale { latest = lastOnSale }
        // "Arrive by Dec 10" when you leave on Dec 10 means that day, not the
        // day before (it ruled out every flight).
        if let by = LocalDate(plan.arriveBy), by <= earliest { plan.arriveBy = "" }
        if let asked = reading.cappedFrom {
            notice += "I can look at stays of up to \(TripReading.maxNights) nights, so this is \(TripReading.maxNights) instead of \(asked). "
        }
        // "December 10 to 14" sometimes comes back as a departure window
        // ending on the return day: it's one fixed trip.
        if let back = returnDate, latest >= back { latest = earliest }

        var nights: ClosedRange<Int>?
        if !plan.oneWay {
            if let back = returnDate, earliest == latest, earliest.days(until: back) > 0 {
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
        if plan.useCalendar {
            if await CalendarReader.requestAccess() {
                busy = CalendarReader.busyBlocks(from: earliest, to: lastDay, calendarIDs: [])
                usedCalendar = true
            }
        }
        let holidays = CalendarReader.holidays(from: earliest, to: lastDay)

        let request = PriceScanner.Request(
            origins: origins,
            destinations: flyTo,
            earliest: earliest,
            latest: latest,
            nights: nights,
            passengers: Passengers(adults: plan.adults, children: plan.children),
            cabin: plan.cabinClass,
            nonstopOnly: plan.nonstopOnly,
            departAfterMinute: plan.departAfterHour >= 0 ? plan.departAfterHour * 60 : nil,
            arriveBeforeMinute: plan.arriveBeforeHour > 0 ? plan.arriveBeforeHour * 60 : nil,
            returnBeforeMinute: plan.returnBeforeHour > 0 ? plan.returnBeforeHour * 60 : nil,
            returnAfterMinute: reading.returnAfter.map { $0 * 60 },
            arriveBy: Self.upcoming(LocalDate(plan.arriveBy)),
            departWeekdays: reading.weekdays,
            busy: busy,
            holidays: holidays,
            limit: plan.intent == .ballpark ? 6 : PriceScanner.maxPairs
        )
        let pairs = PriceScanner.datePairs(for: request)
        let originName = origin?.name ?? origins.joined(separator: "/")
        messages.append(AskMessage(role: .assistant, text: "", attachment: .plan(chips(plan, origin: originName, destination: destination.name,
                                                                                         earliest: earliest, latest: latest, nights: nights,
                                                                                         usedCalendar: usedCalendar,
                                                                                         returnAfter: nights == nil ? nil : reading.returnAfter))))
        guard !pairs.isEmpty else {
            say(usedCalendar ? "Your calendar doesn't leave a gap for that trip. Want to try other dates?"
                : "I couldn't fit that trip into those dates. Try a wider range, or tell me exactly when you leave and come back.")
            return
        }

        let results = await PriceScanner.search(request, pairs: pairs) { [weak self] done, total in
            self?.progress = (done, total)
        }
        guard results.contains(where: { !$0.flights.isEmpty }) else {
            // Tell apart Google not answering, no flights at all, and
            // flights that just don't fit the times asked for.
            if results.isEmpty {
                say(notice + "Google Flights didn't answer just now. Try again in a moment.")
            } else if results.allSatisfy({ $0.found == 0 }) {
                say(notice + "Google Flights shows no flights to \(destination.name) on those dates. Want to try other dates?")
            } else {
                say(notice + "There are flights to \(destination.name), but none at the times you asked for. Want me to loosen the times?")
            }
            return
        }
        let place = destination.note.map { $0 + " " } ?? ""

        let travelers = request.passengers.total
        if plan.intent == .ballpark {
            guard let picture = PriceScanner.ballpark(from: results, currency: "USD") else {
                say("I couldn't get prices for that. Try again in a moment.")
                return
            }
            let text = place + ballparkReply(picture, destination: destination.name, earliest: earliest, latest: latest,
                                             oneWay: nights == nil, travelers: travelers)
            messages.append(AskMessage(role: .assistant, text: notice + text + " Want me to find specific flights?",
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
            let text = place + optionsReply(options, destination: destination.name, earliest: earliest, latest: latest,
                                            request: request, usedCalendar: usedCalendar)
            messages.append(AskMessage(role: .assistant, text: notice + text + " Want me to save one?", attachment: .options(options)))
        }
    }

    private func say(_ text: String) {
        messages.append(AskMessage(role: .assistant, text: text))
    }

    // MARK: Keeping the model honest

    /// Drops a destination or dates the traveler never mentioned. The small
    /// on-device model tends to fill blanks with something plausible
    /// ("JFK" for "where should I go?", all of December for no dates).
    private func grounded(_ plan: TripPlan, message: String, previous: TripPlan?, reading read: TripReading) -> TripPlan {
        var p = plan
        let carried = previous?.destination == p.destination && previous?.destination.isEmpty == false
        if !p.destination.isEmpty && !carried && !Self.mentions(p.destination, in: message) {
            p.destination = ""
        }
        let hadDates = previous.map { !$0.earliestDeparture.isEmpty || !$0.returnDate.isEmpty || $0.minNights > 0 } ?? false
        if !hadDates && !DateCues.mentioned(in: message) {
            p.earliestDeparture = ""
            p.latestDeparture = ""
            p.returnDate = ""
            p.arriveBy = ""
            p.minNights = 0
            p.maxNights = 0
        }
        // Travelers carried over from an earlier trip ("2 adults" from the
        // last question) don't belong to a new one nobody else was mentioned for.
        let newTrip = previous == nil || (previous?.destination != p.destination && !p.destination.isEmpty)
        if newTrip && !Self.mentionsCompany(message) {
            p.adults = 1
            p.children = 0
        }

        // Dates and trip shape read from the message itself win over the
        // model's (see TripReader).
        if let out = read.earliest {
            p.earliestDeparture = out.iso
            p.latestDeparture = (read.latest ?? out).iso
            p.returnDate = read.back?.iso ?? ""
        }
        if let n = read.nights {
            p.minNights = n.lowerBound
            p.maxNights = n.upperBound
        } else if read.back != nil || (newTrip && read.hasDates) {
            // A fixed day back, or no stay said: the model's stay was made up
            // (30 nights for "the summer").
            p.minNights = 0
            p.maxNights = 0
        }
        // "What about a day later?": the same trip, moved.
        if let shift = read.shiftDays, !read.hasDates, let previous {
            let move = { (s: String) in LocalDate(s).map { $0.adding(days: shift).iso } ?? s }
            p.earliestDeparture = move(previous.earliestDeparture)
            p.latestDeparture = move(previous.latestDeparture)
            p.returnDate = move(previous.returnDate)
            p.minNights = previous.minNights
            p.maxNights = previous.maxNights
        }
        if let adults = read.adults {
            p.adults = max(1, adults)
            p.children = read.children ?? 0
        }
        if read.useCalendar { p.useCalendar = true } else if newTrip { p.useCalendar = false }
        if let oneWay = read.oneWay {
            p.oneWay = oneWay
        } else if newTrip {
            // Nobody said one way: a trip comes back.
            p.oneWay = false
        } else if let previous {
            p.oneWay = previous.oneWay
        }
        if newTrip {
            // Times only from what the message says: the model mixed them up
            // ("can't leave before 3pm" also became a landing limit, which
            // ruled out every flight to New York).
            p.departAfterHour = read.departAfter ?? -1
            p.arriveBeforeHour = read.arriveBefore ?? -1
            p.returnBeforeHour = read.returnBefore ?? -1
            p.nonstopOnly = read.nonstop
        } else {
            if let h = read.departAfter { p.departAfterHour = h }
            if let h = read.arriveBefore { p.arriveBeforeHour = h }
            if let h = read.returnBefore { p.returnBeforeHour = h }
            if read.nonstop { p.nonstopOnly = true }
        }
        // "Land by noon" is a time on the day you leave, not a date.
        if read.arriveBefore != nil { p.arriveBy = "" }
        return p
    }

    private static func says(_ pattern: String, in message: String) -> Bool {
        message.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "Me and my girlfriend", "the four of us", "with the kids"…
    private static func mentionsCompany(_ message: String) -> Bool {
        let tokens = Set(message.lowercased().components(separatedBy: CharacterSet.letters.inverted))
        let cues: Set<String> = ["we", "us", "our", "with", "family", "kids", "kid", "children", "child", "son", "daughter",
                                 "wife", "husband", "girlfriend", "boyfriend", "partner", "friend", "friends", "mom", "dad",
                                 "parents", "people", "adults", "adult", "travelers", "two", "three", "four", "five", "six", "both", "group"]
        return !tokens.isDisjoint(with: cues)
    }

    /// True if the traveler named this place: a word of it ("Cary"), or the
    /// city or country of the airport it points to ("Malé" for "Maldives").
    private static func mentions(_ place: String, in message: String) -> Bool {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) }
        var text = fold(message)
        // Short names people use ("NYC" for New York).
        let nicknames = ["nyc": "new york", "la": "los angeles", "sf": "san francisco", "dc": "washington",
                         "vegas": "las vegas", "philly": "philadelphia", "nola": "new orleans", "socal": "los angeles",
                         "atl": "atlanta", "chi": "chicago"]
        let words = text.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        for word in words { if let long = nicknames[word] { text += " " + long } }
        let skip: Set<String> = ["usa", "the", "city", "island", "islands", "airport", "international", "north", "south", "east", "west", "new",
                                 // Not places: "somewhere warm" came back as "Warm location".
                                 "warm", "sunny", "hot", "cold", "nice", "cheap", "somewhere", "anywhere", "location", "place",
                                 "destination", "beach", "beaches", "tropical", "fun", "far", "away"]
        // A typo still counts ("Pheonix" for Phoenix).
        let close = { (want: String) -> Bool in
            let limit = want.count >= 7 ? 2 : (want.count >= 5 ? 1 : 0)
            return limit > 0 && words.contains { abs($0.count - want.count) <= limit && Self.distance($0, want) <= limit }
        }
        func named(_ s: String) -> Bool {
            fold(s).components(separatedBy: CharacterSet.letters.inverted)
                .filter { $0.count >= 3 && !skip.contains($0) }
                .contains { text.contains($0) || close($0) }
        }
        if named(place) { return true }
        let english = Locale(identifier: "en_US")
        let related = Directory.searchAirports(place, limit: 3).flatMap { airport in
            [airport.city, airport.country.flatMap { english.localizedString(forRegionCode: $0) }].compactMap { $0 }
        }
        return related.contains(where: named)
    }

    /// Edit distance (insert, delete, swap a letter), for typos.
    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var row = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = row
        }
        return previous[b.count]
    }

    /// A "this month" date the model put in the past, moved forward a year.
    private static func upcoming(_ date: LocalDate?) -> LocalDate? {
        guard var d = date else { return nil }
        let today = LocalDate(Date())
        while d < today, d.year < today.year + 2 { d.year += 1 }
        return d
    }

    /// One honest line up front when they asked for something Ask can't do.
    private static func notice(for message: String) -> String {
        let text = message.lowercased()
        let has = { (words: [String]) in words.contains { text.range(of: "\\b\($0)\\b", options: .regularExpression) != nil } }
        let ground: [(words: [String], plural: String)] = [
            (["train", "trains", "rail", "amtrak"], "trains"), (["bus", "buses"], "buses"),
            (["ferry", "ferries", "boat"], "boats"), (["cruise", "cruises"], "cruises"),
        ]
        if let match = ground.first(where: { has($0.words) }) {
            return "I only do flights, not \(match.plural). "
        }
        if has(["hotel", "hotels", "airbnb", "rental car", "car rental"]) {
            return "I can't help with places to stay or cars, just flights. "
        }
        if has(["book me", "book it", "book a", "book the", "can you book"]) {
            return "I can't book for you, but you can book any option on Google Flights. "
        }
        if let topic = infoTopic(text) {
            return "I can't help with \(topic), just flights. "
        }
        return ""
    }

    /// Questions about the trip that aren't flights.
    private static func infoTopic(_ text: String) -> String? {
        let topics: [(pattern: String, name: String)] = [
            (#"\b(visa|visas|passport|passports|entry requirements?)\b"#, "visas or entry rules"),
            (#"\b(weather|temperature|rain|snow|climate)\b"#, "weather"),
            (#"\b(vaccine|vaccines|covid|shots)\b"#, "health rules"),
            (#"\b(restaurant|restaurants|things to do|sightseeing|tours?)\b"#, "things to do there"),
            (#"\b(currency|exchange rate)\b"#, "money questions"),
        ]
        return topics.first { text.range(of: $0.pattern, options: [.regularExpression, .caseInsensitive]) != nil }?.name
    }

    private static func asksForInfo(_ text: String) -> Bool {
        infoTopic(text) != nil && !says(#"\b(flight|flights|fly|flying|ticket|tickets|fare|fares)\b"#, in: text)
    }

    private static func hourText(_ h: Int) -> String {
        "\(h == 0 ? 12 : (h > 12 ? h - 12 : h)) \(h < 12 ? "AM" : "PM")"
    }

    // MARK: Facts for the model

    private func describe(_ option: TripOption) -> String {
        guard let out = option.outbound else { return "" }
        var s = "\(Format.airlines(out)) \(out.origin ?? "")→\(out.destination ?? "") leaving \(out.departure?.date.shortString ?? "") \(out.departure?.timeString ?? "")"
        if let back = option.returnFlight { s += ", back \(back.departure?.date.shortString ?? "")" }
        s += ", \(Format.price(option.total, currency: option.currency))"
        return s
    }

    // MARK: Replies

    // Written here rather than by the model: the small model echoed its
    // facts back ("Trip: from San Francisco to Austin, round trip. Option
    // 1: …") or got them wrong ("$940 nonstop" when nonstop was $1,170).
    // The cards carry the details; the reply says what they are.

    private func optionsReply(_ options: [TripOption], destination: String, earliest: LocalDate, latest: LocalDate,
                              request: PriceScanner.Request, usedCalendar: Bool) -> String {
        let oneWay = request.nights == nil
        let kind = oneWay ? "one-way flight" : "round trip"
        let travelers = request.passengers.total
        let cheapest = options.compactMap(\.total).min()
        let currency = options.first?.currency ?? "USD"
        var line: String
        if options.count == 1, let o = options.first, let out = o.outbound?.departure?.date {
            line = "The cheapest \(kind) to \(destination) leaves \(out.displayString)"
            if let back = o.returnFlight?.departure?.date { line += " and comes back \(back.displayString)" }
            line += ": \(Format.price(o.total, currency: o.currency))"
        } else {
            let when = earliest == latest ? "on \(earliest.displayString)" : Self.window(earliest, latest)
            line = "The \(options.count) cheapest \(kind)s to \(destination) \(when) start at \(Format.price(cheapest, currency: currency))"
        }
        if travelers > 1 {
            line += " for \(travelers) travelers"
            if let each = Format.perPerson(cheapest, travelers: travelers, currency: currency) { line += " (\(each))" }
        }
        var lines = [line + "."]
        lines += timeLines(request)
        if let holiday = reading.holiday { lines.append("Dates are built around \(holiday).") }
        if usedCalendar { lines.append("I planned around your calendar.") }
        let tricky = options.indices.filter { i in
            options[i].flights.contains { LayoverVerdict.check($0).contains { $0.level == .tight || $0.redFlag != nil } }
        }
        if !tricky.isEmpty {
            let names = tricky.map { "\($0 + 1)" }.joined(separator: " and ")
            lines.append("Option \(names) \(tricky.count == 1 ? "has" : "have") a tight or tricky connection.")
        }
        return lines.joined(separator: " ")
    }

    private func ballparkReply(_ b: Ballpark, destination: String, earliest: LocalDate, latest: LocalDate,
                               oneWay: Bool, travelers: Int) -> String {
        let p = { (v: Double) in Format.price(v, currency: b.currency) }
        var line = "\(oneWay ? "One-way flights" : "Round trips") to \(destination) \(Self.window(earliest, latest))"
        line += b.low == b.high ? " are about \(p(b.low))" : " run \(p(b.low))–\(p(b.high)), typically \(p(b.median))"
        if travelers > 1 { line += " for \(travelers) travelers" }
        var lines = [line + "."]
        var cheapest = "Cheapest: \(b.cheapestDeparture.shortString)"
        if let back = b.cheapestReturn { cheapest += " – \(back.shortString)" }
        lines.append(cheapest + ".")
        if let n = b.nonstopLow, n > b.low { lines.append("Nonstop from \(p(n)).") }
        if let holiday = reading.holiday { lines.append("Dates are built around \(holiday).") }
        return lines.joined(separator: " ")
    }

    /// "in January", "in June–July", or "between Jan 4 and Feb 2".
    private static func window(_ a: LocalDate, _ b: LocalDate) -> String {
        // Calendar.current carries the locale; a bare Gregorian calendar
        // names months "M01".
        let names = Calendar.current.monthSymbols
        let monthEnd = { (d: LocalDate) in d.adding(days: 1).month != d.month }
        let wholeStart = a.day <= 2 || a == LocalDate(Date()).adding(days: 1)
        if wholeStart, monthEnd(b) {
            if a.month == b.month { return "in \(names[a.month - 1])" }
            if a.days(until: b) < 70 { return "in \(names[a.month - 1])–\(names[b.month - 1])" }
        }
        return "between \(a.shortString) and \(b.shortString)"
    }

    /// The times asked for, said as met.
    private func timeLines(_ r: PriceScanner.Request) -> [String] {
        var lines: [String] = []
        if let m = r.departAfterMinute { lines.append("All leave after \(Self.hourText(m / 60)).") }
        if let m = r.arriveBeforeMinute { lines.append("All land by \(Self.hourText(m / 60)) the same day.") }
        if r.nights != nil, let m = r.returnBeforeMinute { lines.append("Every flight home leaves before \(Self.hourText(m / 60)).") }
        if r.nights != nil, let m = r.returnAfterMinute { lines.append("Every flight home leaves after \(Self.hourText(m / 60)).") }
        return lines
    }

    private func chips(_ plan: TripPlan, origin: String, destination: String, earliest: LocalDate, latest: LocalDate,
                       nights: ClosedRange<Int>?, usedCalendar: Bool, returnAfter: Int?) -> [String] {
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
        if plan.departAfterHour >= 0 { c.append("Leave after \(Self.hourText(plan.departAfterHour))") }
        if let by = LocalDate(plan.arriveBy) { c.append("Arrive by \(by.shortString)") }
        if plan.arriveBeforeHour > 0 { c.append("Land by \(Self.hourText(plan.arriveBeforeHour))") }
        if plan.returnBeforeHour > 0, nights != nil { c.append("Home flight before \(Self.hourText(plan.returnBeforeHour))") }
        if let h = returnAfter { c.append("Home flight after \(Self.hourText(h))") }
        if plan.nonstopOnly { c.append("Nonstop") }
        if usedCalendar { c.append("Around your calendar") }
        if plan.intent == .ballpark { c.append("Ballpark") }
        return c
    }
}

// MARK: - Dates

/// Whether a message says anything about when. Used to drop dates the
/// model filled in on its own.
enum DateCues {
    private static let words = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
        "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "today", "tomorrow", "tonight", "weekend", "week", "weeks", "month", "months", "next", "this", "soon",
        "spring", "summer", "fall", "autumn", "winter", "christmas", "thanksgiving", "easter", "holiday", "holidays",
        "break", "night", "nights", "day", "days", "anytime", "whenever",
        "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre",
    ]

    static func mentioned(in message: String) -> Bool {
        let text = message.lowercased()
        if text.contains(where: \.isNumber) { return true }
        let tokens = Set(text.components(separatedBy: CharacterSet.letters.inverted))
        return words.contains { tokens.contains($0) }
    }
}
