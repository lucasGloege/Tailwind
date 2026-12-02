import FlightKit
import Foundation

/// Reads the dates and the shape of a trip straight from what the traveler
/// typed, without the model. The small on-device model is good at places but
/// unreliable with dates: it dropped returns ("Denver, out the 20th, back
/// the 23rd" became one way), missed relative dates ("next Friday", "next
/// month", MLK weekend) and invented stays (30 nights for "the summer").
/// Whatever this finds wins over the model; what it doesn't find is left to
/// the model.
struct TripReading: Equatable {
    var earliest: LocalDate?
    var latest: LocalDate?
    /// A fixed day back ("Jan 15 to Jan 18").
    var back: LocalDate?
    var nights: ClosedRange<Int>?
    /// Days a departure may fall on (1 = Sunday … 7 = Saturday), for weekends.
    var weekdays: Set<Int>?
    /// true: said one way. false: a round trip is clear (a day back, a stay,
    /// "round trip"). nil: not said.
    var oneWay: Bool?
    /// Hours (0–23).
    var departAfter: Int?
    var arriveBefore: Int?
    var returnAfter: Int?
    var returnBefore: Int?
    var nonstop = false
    /// The stay they asked for when it was longer than Ask searches (30 nights).
    var cappedFrom: Int?
    var holiday: String?
    /// Travelers, when the message counts them ("me and my girlfriend",
    /// "3 people", "my wife and our two kids").
    var adults: Int?
    var children: Int?
    /// "A day later", "a week earlier": move the last trip's dates.
    var shiftDays: Int?
    var useCalendar = false

    var hasDates: Bool { earliest != nil }
    /// Said anything about how long they stay.
    var hasStay: Bool { back != nil || nights != nil }

    static let maxNights = 30
}

enum TripReader {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let month = #"(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"#
    private static let weekdayNames = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
    private static let clock = #"(noon|midnight|\d{1,2})(?::(\d\d))? ?([ap])?\.?m?\.?"#
    private static let home = #"(?:(?:fly|flying|head|heading|come|coming|get|getting|go|going) (?:home|back)|return\w*|flight (?:home|back))"#

    static func read(_ message: String, today: LocalDate = LocalDate(Date())) -> TripReading {
        let t = normalized(message)
        var r = TripReading()
        let tomorrow = today.adding(days: 1)

        // MARK: Fixed dates

        // "Jan 15 to Jan 18", "December 10 - 14", "December 26 to January 2".
        if let m = t.first(#"\b\#(month)\.? (\d{1,2})(?:,? \d{4})? ?(?:-|to|through|thru|until|till) ?(?:\#(month)\.? )?(\d{1,2})\b"#),
           let m1 = mon(m[1]), let d1 = int(m[2]), let d2 = int(m[4]),
           let out = upcoming(month: m1, day: d1, today: today) {
            var m2 = mon(m[3]) ?? m1
            if m[3] == nil && d2 < d1 { m2 = m1 % 12 + 1 }
            if let back = onOrAfter(out, month: m2, day: d2) {
                r.earliest = out; r.latest = out; r.back = back
            }
        }
        // "out the 20th, back the 23rd" (ordinals are already stripped).
        if !r.hasDates, let m = t.first(#"\bout (?:on )?(?:the )?(?:\#(month) )?(\d{1,2})\b.*?\bback (?:on )?(?:the )?(?:\#(month) )?(\d{1,2})\b"#),
           let d1 = int(m[2]), let d2 = int(m[4]) {
            let out = mon(m[1]).flatMap { upcoming(month: $0, day: d1, today: today) } ?? nextDay(of: d1, from: today)
            if let out {
                let back = mon(m[3]).flatMap { onOrAfter(out, month: $0, day: d2) } ?? nextDay(of: d2, from: out)
                if let back { r.earliest = out; r.latest = out; r.back = back }
            }
        }
        // One day: "November 15", "15 March", "January 5".
        if !r.hasDates {
            var day: LocalDate?
            if let m = t.first(#"\b\#(month)\.? (\d{1,2})\b(?! ?(?:am|pm|a\.m|p\.m|:))"#), let mo = mon(m[1]), let d = int(m[2]) {
                day = upcoming(month: mo, day: d, today: today)
            } else if let m = t.first(#"\b(\d{1,2}) (?:of )?\#(month)\b"#), let mo = mon(m[2]), let d = int(m[1]) {
                day = upcoming(month: mo, day: d, today: today)
            }
            if let day { r.earliest = day; r.latest = day }
        }
        if !r.hasDates {
            if t.has(#"\btomorrow\b"#) {
                r.earliest = tomorrow; r.latest = tomorrow
            } else if t.has(#"\b(?:today|tonight)\b"#) {
                r.earliest = today; r.latest = today
            }
        }
        // "next Friday", "this Saturday", "on Monday": the next one after today.
        if !r.hasDates, let m = t.first(#"\b(?:next|this|on|coming) (sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b"#),
           let name = m[1], let index = weekdayNames.firstIndex(of: name) {
            let day = next(weekday: index + 1, after: today)
            r.earliest = day; r.latest = day
        }

        // MARK: Holidays

        if !r.hasDates {
            // Monday holidays: leave the Friday or Saturday before.
            let mondays: [(pattern: String, month: Int, nth: Int, name: String)] = [
                (#"\b(?:mlk|martin luther king)\b"#, 1, 3, "Martin Luther King Jr. Day"),
                (#"\bpresidents'? day\b"#, 2, 3, "Presidents' Day"),
                (#"\bmemorial day\b"#, 5, -1, "Memorial Day"),
                (#"\blabor day\b"#, 9, 1, "Labor Day"),
            ]
            if let h = mondays.first(where: { t.has($0.pattern) }) {
                var day = nth(weekday: 2, nth: h.nth, month: h.month, year: today.year)
                if day < today { day = nth(weekday: 2, nth: h.nth, month: h.month, year: today.year + 1) }
                r.earliest = day.adding(days: -3)
                r.latest = day.adding(days: -2)
                r.nights = t.has(#"\blong weekend\b"#) ? 3...4 : 2...3
                r.holiday = h.name
            } else if t.has(#"\bthanksgiving\b"#) {
                var day = nth(weekday: 5, nth: 4, month: 11, year: today.year)
                if day < today { day = nth(weekday: 5, nth: 4, month: 11, year: today.year + 1) }
                r.earliest = day.adding(days: -2)
                r.latest = day.adding(days: -1)
                r.holiday = "Thanksgiving"
            } else if t.has(#"\bspring break\b"#) {
                let year = today.month < 3 ? today.year : today.year + 1
                r.earliest = LocalDate(year: year, month: 3, day: 7)
                r.latest = LocalDate(year: year, month: 4, day: 4)
                r.holiday = "spring break"
            }
        }

        // MARK: Windows

        if !r.hasDates {
            if t.has(#"\bnext month\b"#) {
                let (y, mo) = today.month == 12 ? (today.year + 1, 1) : (today.year, today.month + 1)
                r.earliest = LocalDate(year: y, month: mo, day: 1)
                r.latest = monthEnd(year: y, month: mo)
            } else if t.has(#"\bthis month\b"#) {
                r.earliest = tomorrow
                r.latest = max(tomorrow, monthEnd(year: today.year, month: today.month))
            } else if let m = t.first(#"\b(this|next) weekend\b"#) {
                var friday = next(weekday: 6, after: today)
                // On a weekend, "next weekend" means the one after this.
                if m[1] == "next", [1, 6, 7].contains(today.weekday) { friday = friday.adding(days: 7) }
                r.earliest = friday
                r.latest = friday.adding(days: 1)
            } else if t.has(#"\bnext week\b"#) {
                let monday = next(weekday: 2, after: today)
                r.earliest = monday
                r.latest = monday.adding(days: 6)
            } else if let m = t.first(#"\b(early|mid|late)?[ -]?\#(month)\b"#), let mo = mon(m[2]),
                      m[2] != "may" || t.has(#"\b(?:in|during|for|over|around|early|mid|late|of|this|next|by) may\b"#) {
                let year = mo >= today.month ? today.year : today.year + 1
                var start = mo == today.month ? tomorrow : LocalDate(year: year, month: mo, day: 1)
                var end = monthEnd(year: start.year, month: mo)
                switch m[1] ?? "" {
                case "early": end = LocalDate(year: start.year, month: mo, day: 10)
                case "mid": start = LocalDate(year: start.year, month: mo, day: 10); end = LocalDate(year: start.year, month: mo, day: 20)
                case "late": start = LocalDate(year: start.year, month: mo, day: 20)
                default: break
                }
                r.earliest = max(start, tomorrow)
                r.latest = max(end, max(start, tomorrow))
            } else if let m = t.first(#"\b(spring|summer|fall|autumn|winter)\b"#), let season = m[1] {
                let (first, last): (Int, Int) = switch season {
                case "spring": (3, 5)
                case "summer": (6, 8)
                case "winter": (12, 2)
                default: (9, 11)
                }
                if season == "winter" {
                    if today.month <= 2 {
                        r.earliest = tomorrow; r.latest = monthEnd(year: today.year, month: 2)
                    } else {
                        r.earliest = max(tomorrow, LocalDate(year: today.year, month: 12, day: 1))
                        r.latest = monthEnd(year: today.year + 1, month: 2)
                    }
                } else {
                    var year = today.year
                    if monthEnd(year: year, month: last) < today { year += 1 }
                    r.earliest = max(tomorrow, LocalDate(year: year, month: first, day: 1))
                    r.latest = monthEnd(year: year, month: last)
                }
            }
        }

        // MARK: Stay

        if r.nights == nil {
            if let m = t.first(#"\b(\d{1,2}) ?(?:-|to|or) ?(\d{1,2}) nights?\b"#), let a = int(m[1]), let b = int(m[2]) {
                r.nights = min(a, b)...max(a, b)
            } else if let m = t.first(#"\b(\d{1,3}) nights?\b"#), let n = int(m[1]) {
                r.nights = n...n
            } else if let m = t.first(#"\b(\d{1,2}) ?(?:-|to|or) ?(\d{1,2}) days?\b"#), let a = int(m[1]), let b = int(m[2]) {
                r.nights = max(1, min(a, b) - 1)...max(1, max(a, b) - 1)
            } else if let m = t.first(#"\b(\d{1,3}) days?\b"#), let n = int(m[1]),
                      !t.has(#"\b\d{1,3} days? (?:later|earlier|before|after|from|ago)\b"#) {
                r.nights = max(1, n - 1)...max(1, n - 1)
            } else if let m = t.first(#"\b(\d) weeks?\b"#), let n = int(m[1]), !t.has(#"\b\d weeks? (?:later|earlier|before|after|from|ago)\b"#) {
                r.nights = (7 * n - 1)...(7 * n + 1)
            } else if t.has(#"\b(?:a|for a|1) week\b"#) && !t.has(#"\b(?:next|this) week\b"#)
                        && !t.has(#"\b(?:a|1) week (?:later|earlier|before|after|sooner)\b"#) {
                r.nights = 6...8
            } else if t.has(#"\blong weekend\b"#) {
                r.nights = 3...4
                r.weekdays = [5, 6, 7]
            } else if t.has(#"\bweekend\b"#) {
                r.nights = 2...3
                r.weekdays = [6, 7]
            }
        }
        if let n = r.nights, n.upperBound > TripReading.maxNights {
            r.cappedFrom = n.upperBound
            r.nights = min(n.lowerBound, TripReading.maxNights)...TripReading.maxNights
        }
        if let out = r.earliest, let back = r.back, out.days(until: back) > TripReading.maxNights {
            r.cappedFrom = out.days(until: back)
            r.back = out.adding(days: TripReading.maxNights)
        }

        // MARK: Trip type

        if t.has(#"\b(?:one|1) ?-?way\b"#) {
            r.oneWay = true
        } else if r.hasStay || t.has(#"\bround ?-?trip\b"#) {
            r.oneWay = false
        }

        // MARK: Times

        if let m = t.first(#"\b(?:can'?t|cannot|can not|not) (?:leave|fly|go|depart) (?:until|before|till) \#(clock)"#)
            ?? t.first(#"\b(?:leave|leaving|depart\w*|fly out|go) (?:after|from) \#(clock)"#) {
            r.departAfter = hour(m[1], meridiem: m[3])
        }
        if let m = t.first(#"\b(?:land|arrive|get there|be there|get in)\w* (?:by|before) \#(clock)"#) {
            r.arriveBefore = hour(m[1], meridiem: m[3])
        }
        if t.has(#"\#(home)[^.]{0,20}\bevening\b"#) || t.has(#"\bevening (?:flight )?(?:home|back)\b"#) {
            r.returnAfter = 17
        } else if t.has(#"\#(home)[^.]{0,20}\bafternoon\b"#) {
            r.returnAfter = 12
        }
        if t.has(#"\#(home)[^.]{0,20}\bmorning\b"#) {
            r.returnBefore = 12
        } else if let back = r.back, t.has(#"\bmorning of (?:the )?(?:\#(month) )?\#(back.day)\b"#) {
            r.returnBefore = 12
        }
        r.nonstop = t.has(#"\b(?:non-?stop|direct)\b"#)
        r.useCalendar = t.has(#"\bcalendar\b"#)

        // MARK: Shift

        if let m = t.first(#"\b(a|an|\d{1,2}) (day|week)s? (later|after|earlier|before|sooner)\b"#) {
            let n = int(m[1]) ?? 1
            let size = m[2] == "week" ? 7 : 1
            let sign = ["later", "after"].contains(m[3] ?? "") ? 1 : -1
            r.shiftDays = sign * n * size
        }

        // MARK: Travelers

        let relation = #"(?:wife|husband|girlfriend|boyfriend|partner|fianc[eé]e?|mom|mother|dad|father|brother|sister|friend|roommate|coworker|colleague|boss|grandma|grandpa|grandmother|grandfather|aunt|uncle|cousin)"#
        let kidWords = #"(?:kids|children|sons|daughters|boys|girls|toddlers)"#
        let kids = t.first(#"\b(\d{1,2}) (?:little )?\#(kidWords)\b"#).flatMap { int($0[1]) }
            ?? (t.count(#"(?:,|\band|\bwith|&) ?(?:my|our) (?:son|daughter|kid|child|baby)\b"#)).nonZero
        if let m = t.first(#"\b(\d{1,2}) (?:people|adults|travelers|travellers|persons|passengers|of us)\b"#) ?? t.first(#"\bparty of (\d{1,2})\b"#),
           let n = int(m[1]), n >= 1 {
            let c = min(kids ?? 0, max(0, n - 1))
            r.adults = n - c
            r.children = c
        } else if t.has(#"\b(?:just|only) me\b"#) {
            r.adults = 1
            r.children = 0
        } else {
            // Named company joins "me": ", my wife", "and my girlfriend",
            // "with my brother". "My grandma said…" on its own isn't company.
            let named = t.count(#"(?:,|\band|\bwith|&|\btake|\bbring) ?(?:my|our) \#(relation)\b"#)
            let friends = t.first(#"\b(\d{1,2}) (?:friends|coworkers|colleagues|adults)\b"#).flatMap { int($0[1]) } ?? 0
            if named > 0 || friends > 0 || (kids ?? 0) > 0 {
                r.adults = min(9, 1 + named + friends)
                r.children = kids ?? 0
            }
        }
        return r
    }

    // MARK: Helpers

    /// Lowercased, dashes made plain, "20th" → "20", "four" → "4".
    private static func normalized(_ message: String) -> Pattern {
        var s = message.lowercased()
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "’", with: "'")
        s = s.replacingOccurrences(of: #"(\d)(?:st|nd|rd|th)\b"#, with: "$1", options: .regularExpression)
        // Spanish months ("Vuelos a Cancún en febrero").
        let spanish = ["enero": "january", "febrero": "february", "marzo": "march", "abril": "april", "mayo": "may", "junio": "june",
                       "julio": "july", "agosto": "august", "septiembre": "september", "setiembre": "september",
                       "octubre": "october", "noviembre": "november", "diciembre": "december"]
        for (word, month) in spanish {
            s = s.replacingOccurrences(of: #"\b\#(word)\b"#, with: month, options: .regularExpression)
        }
        s = s.replacingOccurrences(of: #"\ben (january|february|march|april|may|june|july|august|september|october|november|december)\b"#,
                                   with: "in $1", options: .regularExpression)
        for (word, n) in numbers {
            s = s.replacingOccurrences(of: #"\b\#(word)\b"#, with: String(n), options: .regularExpression)
        }
        return Pattern(text: s)
    }

    private static func int(_ s: String?) -> Int? { s.flatMap { Int($0) } }

    private static func mon(_ s: String?) -> Int? {
        guard let s else { return nil }
        return months.firstIndex(of: String(s.prefix(3))).map { $0 + 1 }
    }

    private static func valid(year: Int, month: Int, day: Int) -> LocalDate? {
        guard (1...12).contains(month), day >= 1, day <= monthEnd(year: year, month: month).day else { return nil }
        return LocalDate(year: year, month: month, day: day)
    }

    private static func monthEnd(year: Int, month: Int) -> LocalDate {
        let next = month == 12 ? LocalDate(year: year + 1, month: 1, day: 1) : LocalDate(year: year, month: month + 1, day: 1)
        return next.adding(days: -1)
    }

    /// The next time this month and day come round, today included.
    private static func upcoming(month: Int, day: Int, today: LocalDate) -> LocalDate? {
        if let d = valid(year: today.year, month: month, day: day), d >= today { return d }
        return valid(year: today.year + 1, month: month, day: day)
    }

    /// This month and day on or after `start` (the day back of a trip).
    private static func onOrAfter(_ start: LocalDate, month: Int, day: Int) -> LocalDate? {
        if let d = valid(year: start.year, month: month, day: day), d >= start { return d }
        return valid(year: start.year + 1, month: month, day: day)
    }

    /// The next date with this day of the month ("the 20th"), from `start` on.
    private static func nextDay(of day: Int, from start: LocalDate) -> LocalDate? {
        var d = start
        for _ in 0..<62 {
            if d.day == day { return d }
            d = d.adding(days: 1)
        }
        return nil
    }

    private static func next(weekday: Int, after day: LocalDate) -> LocalDate {
        var d = day.adding(days: 1)
        while d.weekday != weekday { d = d.adding(days: 1) }
        return d
    }

    /// The nth weekday of a month (`nth` -1 is the last one).
    private static func nth(weekday: Int, nth: Int, month: Int, year: Int) -> LocalDate {
        if nth > 0 {
            var d = LocalDate(year: year, month: month, day: 1)
            while d.weekday != weekday { d = d.adding(days: 1) }
            return d.adding(days: 7 * (nth - 1))
        }
        var d = monthEnd(year: year, month: month)
        while d.weekday != weekday { d = d.adding(days: -1) }
        return d
    }

    /// "5 pm" → 17, "noon" → 12, a bare "5" → 17 (nobody lands by 5 am).
    private static func hour(_ text: String?, meridiem: String?) -> Int? {
        switch text ?? "" {
        case "noon": return 12
        case "midnight": return 0
        default: break
        }
        guard var h = int(text), (0...23).contains(h) else { return nil }
        if meridiem == "p", h < 12 { h += 12 }
        if meridiem == "a", h == 12 { h = 0 }
        if meridiem == nil, (1...6).contains(h) { h += 12 }
        return h
    }
}

/// A lowercased message with small regex helpers.
private struct Pattern {
    let text: String

    /// The first match's groups (index 0 is the whole match), nil if none.
    func first(_ pattern: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let range = m.range(at: i)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
    }

    func has(_ pattern: String) -> Bool { first(pattern) != nil }

    func count(_ pattern: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
}

private extension Int {
    var nonZero: Int? { self == 0 ? nil : self }
}

extension TripReading {
    /// A line for the reply's facts when the dates came from a holiday.
    var holidayLine: String { holiday.map { "Dates built around \($0).\n" } ?? "" }
}
