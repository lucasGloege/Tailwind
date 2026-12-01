import EventKit
import FlightKit
import Foundation

extension LocalDate {
    func adding(days: Int) -> LocalDate {
        LocalDate(Calendar.current.date(byAdding: .day, value: days, to: localNoon) ?? localNoon)
    }

    /// 1 = Sunday … 7 = Saturday.
    var weekday: Int { Calendar.current.component(.weekday, from: localNoon) }
}

/// A stretch of time you're busy, from your calendar.
struct BusyBlock {
    var start: Date
    var end: Date
    var isAllDay: Bool
}

/// A public holiday from the phone's holiday calendar.
struct Holiday {
    var name: String
    var date: LocalDate
}

/// Reads your calendars on the phone. Only the times you're busy are used;
/// event titles never leave this file (holiday names excepted).
enum CalendarReader {
    private static let store = EKEventStore()

    static var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    @discardableResult
    static func requestAccess() async -> Bool {
        if hasAccess { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    /// Calendars you can pick from in Settings (holiday calendars left out).
    static func calendars() -> [EKCalendar] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event)
            .filter { !isHolidayCalendar($0) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private static func isHolidayCalendar(_ calendar: EKCalendar) -> Bool {
        calendar.type == .subscription && calendar.title.localizedCaseInsensitiveContains("holiday")
            || calendar.title.localizedCaseInsensitiveContains("holidays")
    }

    /// Busy time in the chosen calendars (all calendars if none chosen).
    static func busyBlocks(from start: LocalDate, to end: LocalDate, calendarIDs: [String]) -> [BusyBlock] {
        guard hasAccess else { return [] }
        let all = calendars()
        let chosen = calendarIDs.isEmpty ? all : all.filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        let from = Calendar.current.startOfDay(for: start.localNoon)
        let to = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end.localNoon)) ?? end.localNoon
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: chosen)
        return store.events(matching: predicate)
            .filter { $0.availability != .free }
            .map { BusyBlock(start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay) }
    }

    static func holidays(from start: LocalDate, to end: LocalDate) -> [Holiday] {
        guard hasAccess else { return [] }
        let holidayCalendars = store.calendars(for: .event).filter { isHolidayCalendar($0) }
        guard !holidayCalendars.isEmpty else { return [] }
        let from = Calendar.current.startOfDay(for: start.localNoon)
        let to = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end.localNoon)) ?? end.localNoon
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: holidayCalendars)
        return store.events(matching: predicate).map { Holiday(name: $0.title, date: LocalDate($0.startDate)) }
    }
}
