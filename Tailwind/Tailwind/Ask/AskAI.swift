import FlightKit
import Foundation
import FoundationModels

// MARK: - What the model fills in

@Generable
enum AskIntent {
    /// Wants specific flights.
    case findFlights
    /// Wants a general price picture, no specific flights.
    case ballpark
    /// Wants to save one of the options already shown.
    case saveOption
    /// Wants to look at one of the options already shown.
    case openOption
    /// Anything else: thanks, questions about the app, chit-chat.
    case smallTalk
}

@Generable
enum AskCabin {
    case economy, premiumEconomy, business, first
}

/// A flight search, as understood from the conversation. Empty strings and
/// zeros mean "not said".
@Generable
struct TripPlan {
    @Guide(description: "What the traveler wants with this message")
    var intent: AskIntent

    @Guide(description: "Where they want to go, in English: an airport code, a city or a country, exactly as they named it, with no airport code they didn't say. Add the state or country for a small town (\"Cary, North Carolina\"). Empty if they didn't name a place. Never pick a place for them.")
    var destination: String

    @Guide(description: "Where they fly from: an airport code or city. Empty means their home airport.")
    var origin: String

    @Guide(description: "Earliest departure date as YYYY-MM-DD. Empty if not said.")
    var earliestDeparture: String

    @Guide(description: "Latest departure date as YYYY-MM-DD. Same as earliestDeparture for one fixed date. Empty if not said.")
    var latestDeparture: String

    @Guide(description: "A specific return date as YYYY-MM-DD if they gave one. Empty otherwise.")
    var returnDate: String

    @Guide(description: "Shortest stay in nights. 0 if not said.", .range(0...30))
    var minNights: Int

    @Guide(description: "Longest stay in nights. 0 if not said.", .range(0...30))
    var maxNights: Int

    @Guide(description: "True only if they want a one-way flight")
    var oneWay: Bool

    @Guide(description: "Number of adults traveling. 1 unless they mention other people coming along.", .range(1...9))
    var adults: Int

    @Guide(description: "Number of children aged 2 to 11", .range(0...8))
    var children: Int

    @Guide(description: "Cabin class. Economy unless they ask for another.")
    var cabin: AskCabin

    @Guide(description: "On the departure day, the earliest hour (0-23) they can leave, if they say one. -1 if no limit.", .range(-1...23))
    var departAfterHour: Int

    @Guide(description: "A date they must arrive by, YYYY-MM-DD. Empty if none.")
    var arriveBy: String

    @Guide(description: "On the departure day, the hour (0-23) they must land by, e.g. 17 for 'arrive before 5 pm'. -1 if no limit.", .range(-1...23))
    var arriveBeforeHour: Int

    @Guide(description: "On the return day, the latest hour (0-23) the flight home can leave. 'The morning' is 12. -1 if no limit.", .range(-1...23))
    var returnBeforeHour: Int

    @Guide(description: "True only if they insist on nonstop flights")
    var nonstopOnly: Bool

    @Guide(description: "True only if they explicitly ask you to check their calendar")
    var useCalendar: Bool

    @Guide(description: "For saveOption or openOption: the option number they mean, starting at 1. 0 otherwise.", .range(0...5))
    var optionNumber: Int
}

extension TripPlan {
    var cabinClass: CabinClass {
        switch cabin {
        case .economy: .economy
        case .premiumEconomy: .premiumEconomy
        case .business: .business
        case .first: .first
        }
    }

    /// The plan as plain lines, so the next turn can carry it forward.
    var asContext: String {
        var lines: [String] = []
        if !destination.isEmpty { lines.append("destination: \(destination)") }
        if !origin.isEmpty { lines.append("origin: \(origin)") }
        if !earliestDeparture.isEmpty { lines.append("earliest departure: \(earliestDeparture)") }
        if !latestDeparture.isEmpty { lines.append("latest departure: \(latestDeparture)") }
        if !returnDate.isEmpty { lines.append("return date: \(returnDate)") }
        if minNights > 0 || maxNights > 0 { lines.append("nights: \(minNights)-\(maxNights)") }
        if oneWay { lines.append("one way") }
        lines.append("adults: \(adults), children: \(children)")
        if cabin != .economy { lines.append("cabin: \(cabinClass.title)") }
        if departAfterHour >= 0 { lines.append("leave after hour: \(departAfterHour)") }
        if !arriveBy.isEmpty { lines.append("arrive by: \(arriveBy)") }
        if arriveBeforeHour >= 0 { lines.append("land by hour: \(arriveBeforeHour)") }
        if returnBeforeHour >= 0 { lines.append("fly home before hour: \(returnBeforeHour)") }
        if nonstopOnly { lines.append("nonstop only") }
        if useCalendar { lines.append("use calendar") }
        return lines.isEmpty ? "none yet" : lines.joined(separator: "; ")
    }
}

// MARK: - The model

/// Apple's on-device model (Foundation Models). Nothing leaves the phone.
///
/// The bigger Private Cloud Compute model (iOS 27) needs an entitlement on the
/// developer account; once it's enabled, `makeSession` is the one place to
/// switch to it.
enum AskAI {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    /// Why Ask can't run, in plain words.
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case let .unavailable(reason):
            switch reason {
            case .deviceNotEligible:
                return "Ask Tailwind needs an iPhone that supports Apple Intelligence."
            case .appleIntelligenceNotEnabled:
                return "Turn on Apple Intelligence in Settings → Apple Intelligence & Siri to use Ask Tailwind."
            case .modelNotReady:
                return "Apple Intelligence is still getting ready on this iPhone. Try again in a little while."
            @unknown default:
                return "Apple Intelligence isn't available right now."
            }
        }
    }

    /// Loads the on-device model before the first question, so the first
    /// answer doesn't also wait for the model to load. Called when Ask opens.
    static func prewarm() {
        guard isAvailable else { return }
        LanguageModelSession(instructions: "You turn a traveler's message into a flight search plan.").prewarm()
    }

    private static func makeSession(instructions: String) -> LanguageModelSession {
        LanguageModelSession(instructions: instructions)
    }

    private static var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd, EEEE"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    /// Turns the latest message into a full plan, carrying the old one forward.
    static func plan(message: String, current: TripPlan?, options: [String], homeAirports: [String]) async throws -> TripPlan {
        let instructions = """
        You turn a traveler's message into a flight search plan for the Tailwind app.
        Today is \(today). The traveler's home airports: \(homeAirports.isEmpty ? "unknown" : homeAirports.joined(separator: ", ")).
        Turn relative dates into exact future dates in YYYY-MM-DD. Every date is after today: \
        a month or day with no year means the next time it comes, which may be next year. \
        "In March" means earliest March 1 and latest March 31 of the next March. \
        If they give the day they leave and the day they come back ("December 10 to 14", "out the 10th, back the 14th"), \
        earliest and latest departure are both the first day and returnDate is the last day. \
        "A weekend" means leaving Friday or Saturday for 2 to 3 nights. "A long weekend" is 3 to 4 nights. "A week" is 6 to 8 nights. \
        "4 to 5 days" means 3 to 4 nights.
        Leave dates empty if they don't mention when. Leave destination empty if they don't name a place.
        Keep everything from the current plan unless the new message changes it. A new destination starts a new plan.
        Use ballpark when they ask what prices look like, roughly how much something costs, or for a general range. \
        Use findFlights when they want actual flights or change something about the search. \
        Use saveOption when they say yes to saving, or ask to save one of the options. \
        Use openOption when they want to see the details of one option.
        """
        var prompt = "Current plan: \(current?.asContext ?? "none yet")\n"
        if !options.isEmpty {
            prompt += "Options shown to the traveler:\n" + options.enumerated().map { "\($0 + 1)) \($1)" }.joined(separator: "\n") + "\n"
        }
        prompt += "New message: \(message)"
        let session = makeSession(instructions: instructions)
        let response = try await session.respond(to: prompt, generating: TripPlan.self)
        return response.content
    }

    /// A short, friendly answer written only from the facts the app found.
    static func reply(to message: String, facts: String) async -> String? {
        guard isAvailable else { return nil }
        let instructions = """
        You are Ask Tailwind, a friendly helper inside a flight search app. \
        Reply in one to three short sentences, casual and clear. Mention where to and when. \
        Don't say "for 1 traveler". Don't give examples of other trips. \
        Use only the facts you are given. Never make up prices, times, airlines, dates, rules or advice that isn't in the facts. \
        Prices are totals for all travelers unless the facts say "each". No emoji, no lists. \
        Don't open with "Hey" or any greeting. Don't call prices expensive, pricey or cheap; give the numbers. \
        The trip goes from the place in "Trip:" to the destination; never swap them. Airline names are airlines, not places. \
        Use the options' dates exactly as written.
        """
        let session = makeSession(instructions: instructions)
        let prompt = "Traveler said: \(message)\n\nFacts:\n\(facts)\n\nWrite the reply."
        return try? await session.respond(to: prompt).content
    }

    /// One or two lines for the Trip Tip card, from the trip's facts.
    static func tripTip(facts: String) async -> String? {
        guard isAvailable else { return nil }
        let instructions = """
        You write a "Trip Tip" for a booked or saved flight: one or two short, friendly sentences \
        that help the traveler plan around the flight times. Use only the facts given. \
        Never invent rules, visa info, opening hours or prices. No emoji.
        """
        let session = makeSession(instructions: instructions)
        return try? await session.respond(to: "Facts:\n\(facts)\n\nWrite the Trip Tip.").content
    }
}
