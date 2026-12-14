import FlightKit
import Foundation

extension LocalDateTime {
    /// "8:20 PM"
    var timeString: String {
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", h12, minute, hour < 12 ? "AM" : "PM")
    }
}

extension LocalDate {
    private static let mediumFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("EEE MMM d")
        return f
    }()

    /// "Sat, Dec 20"
    var displayString: String { Self.mediumFormatter.string(from: utcStart) }

    private static let shortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("MMM d")
        return f
    }()

    /// "Dec 20"
    var shortString: String { Self.shortFormatter.string(from: utcStart) }

    /// Noon on this date in the phone's time zone (for DatePickers).
    var localNoon: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .now
    }
}

enum Format {
    /// "7h 34m"
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// "5 hours, 2 minutes", for VoiceOver (it reads "5h 2m" letter by letter).
    static func spokenDuration(_ minutes: Int) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.allowedUnits = [.hour, .minute]
        return f.string(from: TimeInterval(minutes * 60)) ?? duration(minutes)
    }

    static func price(_ value: Double?, currency: String) -> String {
        guard let value else { return "—" }
        return value.formatted(.currency(code: currency).precision(.fractionLength(0)))
    }

    static func stops(_ flight: Flight) -> String {
        switch flight.stops {
        case 0: return "Nonstop"
        case 1: return "1 stop · \(flight.layovers.map(\.airport).joined(separator: ", "))"
        default: return "\(flight.stops) stops · \(flight.layovers.map(\.airport).joined(separator: ", "))"
        }
    }

    /// "Nonstop", "1 stop SAN", "2 stops PHX, ORD"
    static func stopsShort(_ flight: Flight) -> String {
        let where_ = flight.layovers.map(\.airport).joined(separator: ", ")
        switch flight.stops {
        case 0: return "Nonstop"
        case 1: return "1 stop \(where_)"
        default: return "\(flight.stops) stops \(where_)"
        }
    }

    static func airlines(_ flight: Flight) -> String {
        if let name = flight.primaryAirlineName { return name }
        return flight.airlineCodes.map { Directory.airline($0)?.name ?? $0 }.joined(separator: ", ")
    }
}
