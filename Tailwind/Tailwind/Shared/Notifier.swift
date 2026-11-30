import FlightKit
import Foundation
import Observation
import UserNotifications

/// Local notifications: price alerts found by the background refresh, and
/// reminders scheduled ahead of time (countdown, check-in, booking nudge).
/// No server: everything is created on the phone.
enum Notifier {
    /// Category the notification content extension draws a mini pass for.
    static let tripCategory = "trip-alert"
    private static let reminderPrefix = "trip-"

    private static var center: UNUserNotificationCenter { .current() }
    private static var alerts: AlertSettings { UserPrefs.shared.settings.alerts }

    /// Asks once; later calls do nothing.
    static func requestPermissionIfNeeded() async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    // MARK: Price alerts

    static func post(_ alerts: [TripAlert]) {
        let on = Self.alerts
        var posted = 0
        defer { LibraryStore.shared.addUnseen(posted) }
        for alert in alerts {
            switch alert.kind {
            case .drop where !on.priceDrop, .jump where !on.priceJump,
                 .target where !on.targetPrice, .nearby where !on.nearby:
                continue
            default:
                break
            }
            let trip = alert.trip
            let content = UNMutableNotificationContent()
            let route = "\(trip.origin) → \(trip.destination)"
            let cur = trip.currency
            let new = Format.price(alert.newPrice, currency: cur)
            switch alert.kind {
            case .drop:
                let diff = Format.price((alert.oldPrice ?? alert.newPrice) - alert.newPrice, currency: cur)
                content.title = "\(route) ▼ \(diff)"
                content.body = "Now \(new) for \(dates(trip)). Lowest it's been since you saved it."
            case .jump:
                let diff = Format.price(alert.newPrice - (alert.oldPrice ?? alert.newPrice), currency: cur)
                content.title = "\(route) went up \(diff)"
                content.body = "Now \(new) for \(dates(trip)). Still want it?"
            case .target:
                content.title = "\(route) hit your target"
                content.body = "\(new) for \(dates(trip)). Your target was \(Format.price(trip.targetPrice, currency: cur))."
            case .nearby:
                let deal = alert.nearby
                let save = Format.price((alert.oldPrice ?? alert.newPrice) - alert.newPrice, currency: cur)
                content.title = "Save \(save) from \(deal?.origin ?? "nearby")"
                content.body = "Same dates, \(deal?.origin ?? "") → \(deal?.destination ?? ""): \(new)."
            }
            posted += 1
            content.sound = .default
            content.badge = NSNumber(value: LibraryStore.shared.unseenAlerts + posted)
            content.categoryIdentifier = tripCategory
            content.threadIdentifier = trip.id.uuidString
            content.userInfo = payload(trip, kind: alert.kind.rawValue, old: alert.oldPrice, new: alert.newPrice)
            let request = UNNotificationRequest(identifier: "alert-\(trip.id.uuidString)-\(alert.kind.rawValue)",
                                                content: content, trigger: nil)
            center.add(request)
        }
    }

    /// Data the notification extension uses to draw its mini pass.
    private static func payload(_ trip: SavedTrip, kind: String, old: Double?, new: Double?) -> [String: Any] {
        var info: [String: Any] = [
            "tripID": trip.id.uuidString,
            "kind": kind,
            "origin": trip.origin,
            "destination": trip.destination,
            "dates": dates(trip),
            "airline": AirlineBrand.name(for: trip.mainAirline ?? ""),
            "color": String(format: "%06X", AirlineBrand.hex(for: trip.mainAirline ?? "") ?? 0xFF6B2C),
            "currency": trip.currency,
        ]
        if let old { info["oldPrice"] = old }
        if let new { info["newPrice"] = new }
        return info
    }

    private static func dates(_ trip: SavedTrip) -> String {
        let dep = trip.departureDate?.shortString ?? ""
        if let ret = trip.returnDate { return "\(dep) – \(ret.shortString)" }
        return dep
    }

    // MARK: Reminders scheduled ahead

    /// Replaces every scheduled trip reminder with a fresh set.
    static func scheduleTripReminders(for trips: [SavedTrip]) {
        let on = alerts
        Task {
            let pending = await center.pendingNotificationRequests()
            let old = pending.map(\.identifier).filter { $0.hasPrefix(reminderPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)

            for trip in trips {
                guard let departure = trip.flights.first?.departure else { continue }
                let id = trip.id.uuidString
                let place = Directory.airport(trip.destination)?.city ?? trip.destination
                let leave = date(departure)

                if trip.isBooked {
                    if on.countdown {
                        for days in [7, 1] {
                            let day = Calendar.current.date(byAdding: .day, value: -days, to: leave.startOfDay) ?? leave
                            schedule("\(reminderPrefix)\(id)-countdown-\(days)",
                                     title: days == 1 ? "Tomorrow: \(place) ✈" : "\(days) days to \(place) ✈",
                                     body: "\(trip.origin) → \(trip.destination) leaves at \(departure.timeString).",
                                     at: at(day, hour: 10), trip: trip)
                        }
                    }
                    if on.checkIn {
                        schedule("\(reminderPrefix)\(id)-checkin",
                                 title: "Check in for \(trip.origin) → \(trip.destination)",
                                 body: "Check-in usually opens 24 hours before departure. Grab a good seat.",
                                 at: leave.addingTimeInterval(-24 * 3600), trip: trip)
                    }
                } else if on.bookingNudge {
                    let day = Calendar.current.date(byAdding: .day, value: -21, to: leave.startOfDay) ?? leave
                    let price = Format.price(trip.currentPrice, currency: trip.currency)
                    schedule("\(reminderPrefix)\(id)-nudge",
                             title: "Still going to \(place)?",
                             body: "Your saved trip leaves in 3 weeks and isn't booked. It's \(price) right now.",
                             at: at(day, hour: 18), trip: trip)
                }
            }
        }
    }

    private static func schedule(_ id: String, title: String, body: String, at date: Date, trip: SavedTrip) {
        guard date > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = tripCategory
        content.userInfo = payload(trip, kind: "reminder", old: nil, new: trip.currentPrice)
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    // MARK: Sunday digest

    private static let lastDigestKey = "lastDigest"

    /// Sends the weekly summary on Sunday from 9 AM, once a week.
    static func sendDigestIfDue(trips: [SavedTrip]) {
        guard alerts.digest else { return }
        let cal = Calendar.current
        let now = Date()
        guard cal.component(.weekday, from: now) == 1, cal.component(.hour, from: now) >= 9 else { return }
        if let last = UserDefaults.standard.object(forKey: lastDigestKey) as? Date,
           now.timeIntervalSince(last) < 6 * 24 * 3600 { return }
        let live = trips.filter { !$0.isBooked && !$0.unavailable }
        guard !live.isEmpty else { return }
        let down = live.filter { ($0.priceChange ?? 0) < 0 }.count
        let up = live.filter { ($0.priceChange ?? 0) > 0 }.count
        let content = UNMutableNotificationContent()
        content.title = "Your board this week"
        var parts = ["\(live.count) trip\(live.count == 1 ? "" : "s") watched"]
        if down > 0 { parts.append("\(down) down") }
        if up > 0 { parts.append("\(up) up") }
        content.body = parts.joined(separator: " · ")
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "digest-\(Int(now.timeIntervalSince1970))", content: content, trigger: nil))
        UserDefaults.standard.set(now, forKey: lastDigestKey)
    }

    // MARK: Dates

    /// A wall-clock time in the phone's current time zone.
    private static func date(_ t: LocalDateTime) -> Date {
        let comps = DateComponents(year: t.date.year, month: t.date.month, day: t.date.day, hour: t.hour, minute: t.minute)
        return Calendar.current.date(from: comps) ?? .distantPast
    }

    private static func at(_ day: Date, hour: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }
}

private extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }
}

/// Where a tapped notification or widget wants to go.
@Observable
final class DeepLink {
    static let shared = DeepLink()
    var tripID: UUID?

    /// tailwind://trip/<uuid>
    func handle(_ url: URL) {
        guard url.scheme == "tailwind", url.host == "trip",
              let id = UUID(uuidString: url.lastPathComponent) else { return }
        tripID = id
    }
}

/// Shows notifications while the app is open and routes taps to the trip.
nonisolated final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let raw = response.notification.request.content.userInfo["tripID"] as? String, let id = UUID(uuidString: raw) {
            await MainActor.run { DeepLink.shared.tripID = id }
        }
    }
}
