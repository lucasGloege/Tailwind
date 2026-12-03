import Foundation

public struct Airport: Hashable, Sendable, Identifiable {
    public enum Size: String, Sendable { case large = "L", medium = "M", small = "S" }

    public var code: String
    public var name: String
    public var city: String?
    public var country: String?
    public var latitude: Double?
    public var longitude: Double?
    public var size: Size
    /// Has scheduled airline service.
    public var scheduled: Bool

    public var id: String { code }

    /// Great-circle distance in kilometres, if both have coordinates.
    public func distanceKm(to other: Airport) -> Double? {
        guard let la1 = latitude, let lo1 = longitude, let la2 = other.latitude, let lo2 = other.longitude else { return nil }
        let r = 6371.0
        let dLat = (la2 - la1) * .pi / 180, dLon = (lo2 - lo1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(la1 * .pi / 180) * cos(la2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

public struct Airline: Hashable, Sendable, Identifiable {
    public var code: String
    public var name: String
    public var id: String { code }
}

/// Airport and airline reference data. Names come from fli's data files;
/// coordinates and cities from OurAirports (public domain).
public enum Directory {
    public static let airports: [Airport] = {
        let geo = Dictionary(load("airport_geo", columns: 7).map { ($0[0], $0) }, uniquingKeysWith: { a, _ in a })
        return load("airports", columns: 2).map { row in
            let g = geo[row[0]]
            return Airport(
                code: row[0],
                name: row[1],
                city: g.flatMap { $0[3].isEmpty ? nil : $0[3] },
                country: g?[4],
                latitude: g.flatMap { Double($0[1]) },
                longitude: g.flatMap { Double($0[2]) },
                size: g.flatMap { Airport.Size(rawValue: $0[5]) } ?? .small,
                scheduled: g?[6] == "1"
            )
        }
    }()

    public static let airlines: [Airline] = load("airlines", columns: 2).map {
        Airline(code: $0[0], name: nameOverrides[$0[0]] ?? $0[1])
    }

    /// Corrections to fli's airline names (e.g. it lists LH as "Lufthansa Cargo").
    private static let nameOverrides: [String: String] = [
        "LH": "Lufthansa",
        "LA": "LATAM Airlines",
        "TP": "TAP Air Portugal",
        "AM": "Aeroméxico",
    ]

    /// Cargo carriers and booking/IT systems — not something you can book a seat on.
    public static func isPassengerAirline(_ airline: Airline) -> Bool {
        let n = airline.name.lowercased()
        return !["cargo", "freight", "systems", "information"].contains { n.contains($0) }
    }

    private static let airportsByCode = Dictionary(airports.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })
    private static let airlinesByCode = Dictionary(airlines.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })

    public static func airport(_ code: String) -> Airport? { airportsByCode[code.uppercased()] }
    public static func airline(_ code: String) -> Airline? { airlinesByCode[code.uppercased()] }

    /// Autocomplete: exact code, then code prefix / city / name matches.
    /// Airports with scheduled service and bigger airports rank first.
    public static func searchAirports(_ text: String, limit: Int = 20) -> [Airport] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let upper = q.uppercased()
        let wanted = searchFold(q)
        func score(_ a: Airport, _ key: SearchKey) -> Int? {
            var s: Int
            if a.code == upper { s = 1000 }
            else if a.code.hasPrefix(upper) { s = 500 }
            else if key.city.contains(wanted) { s = 300 }
            else if key.name.contains(wanted) { s = 200 }
            else { return nil }
            if a.scheduled { s += 50 }
            switch a.size { case .large: s += 30; case .medium: s += 15; case .small: break }
            return s
        }
        return zip(airports, searchKeys)
            .compactMap { a, key in score(a, key).map { (a, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.code < $1.0.code }
            .prefix(limit)
            .map(\.0)
    }

    /// City and name of every airport, lowercased and without accents, made
    /// once: a localized, case-insensitive compare of ~7,900 airports on
    /// every keystroke made typing in the airport picker lag.
    private struct SearchKey { let city: String; let name: String }
    private static let searchKeys: [SearchKey] = airports.map {
        SearchKey(city: searchFold($0.city ?? ""), name: searchFold($0.name))
    }

    private static func searchFold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Loads the airport and airline lists and the search keys now (call it
    /// off the main thread at launch) so the first search doesn't pay for it.
    public static func warmUp() {
        _ = searchKeys.count
        _ = airlines.count
        _ = airportsByCode.count
    }

    /// Major commercial airports (scheduled service, large) within
    /// `radiusKm` of `code`, nearest first, excluding `code` itself.
    public static func nearbyAirports(to code: String, radiusKm: Double = 120, limit: Int = 3) -> [Airport] {
        guard let center = airport(code) else { return [] }
        return airports
            // Only "large" — the medium class includes GA fields like SQL and TEB.
            .filter { $0.code != center.code && $0.scheduled && $0.size == .large }
            .compactMap { a in center.distanceKm(to: a).flatMap { $0 <= radiusKm ? (a, $0) : nil } }
            .sorted { $0.1 < $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    /// The airports a traveler would fly into to reach a spot on the map
    /// (a town with no airport of its own), nearest first. Large airports
    /// within `radiusKm` come first; if there are none, the nearest medium
    /// airports with scheduled service.
    public static func airportsNear(latitude: Double, longitude: Double, radiusKm: Double = 150, limit: Int = 2) -> [Airport] {
        let spot = Airport(code: "", name: "", city: nil, country: nil, latitude: latitude, longitude: longitude, size: .small, scheduled: false)
        let ranked = airports
            .filter { $0.scheduled && $0.size != .small }
            .compactMap { a in spot.distanceKm(to: a).map { (a, $0) } }
            .filter { $0.1 <= radiusKm }
            .sorted { $0.1 < $1.1 }
        let large = ranked.filter { $0.0.size == .large }
        let picks = large.isEmpty ? ranked : large
        return Array(picks.prefix(limit).map(\.0))
    }

    /// A city with several airports people fly from, searched together the
    /// way Google Flights does for "New York" or "London". The Bay Area is
    /// here too: Google only does that for San Jose, not San Francisco.
    public struct Metro: Hashable, Sendable {
        public let name: String
        public let codes: [String]
    }

    public static let metros: [Metro] = [
        Metro(name: "New York", codes: ["JFK", "EWR", "LGA"]),
        Metro(name: "San Francisco Bay Area", codes: ["SFO", "SJC", "OAK"]),
        Metro(name: "Los Angeles", codes: ["LAX", "BUR", "LGB", "SNA", "ONT"]),
        Metro(name: "Chicago", codes: ["ORD", "MDW"]),
        Metro(name: "Washington", codes: ["IAD", "DCA", "BWI"]),
        Metro(name: "Miami", codes: ["MIA", "FLL"]),
        Metro(name: "Houston", codes: ["IAH", "HOU"]),
        Metro(name: "Dallas", codes: ["DFW", "DAL"]),
        Metro(name: "London", codes: ["LHR", "LGW", "STN", "LTN", "LCY"]),
        Metro(name: "Paris", codes: ["CDG", "ORY"]),
        Metro(name: "Milan", codes: ["MXP", "LIN", "BGY"]),
        Metro(name: "Rome", codes: ["FCO", "CIA"]),
        Metro(name: "Tokyo", codes: ["HND", "NRT"]),
        Metro(name: "Osaka", codes: ["KIX", "ITM"]),
        Metro(name: "Seoul", codes: ["ICN", "GMP"]),
        Metro(name: "Shanghai", codes: ["PVG", "SHA"]),
        Metro(name: "Beijing", codes: ["PEK", "PKX"]),
        Metro(name: "Stockholm", codes: ["ARN", "BMA"]),
        Metro(name: "Toronto", codes: ["YYZ", "YTZ"]),
        Metro(name: "São Paulo", codes: ["GRU", "CGH"]),
        Metro(name: "Buenos Aires", codes: ["EZE", "AEP"]),
    ]

    /// Metro areas whose name matches what was typed ("chic", "bay area",
    /// "new york") or that include an airport whose code was typed.
    public static func searchMetros(_ text: String) -> [Metro] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let wanted = fold(q)
        return metros.filter { metro in
            let name = fold(metro.name)
            return name.hasPrefix(wanted) || name.contains(" " + wanted) || metro.codes.contains(q.uppercased())
        }
    }

    /// Large airports with scheduled service in a country (ISO 3166 alpha-2),
    /// best-known hubs first.
    public static func majorAirports(inCountry iso: String, limit: Int = 4) -> [Airport] {
        let country = iso.uppercased()
        let hubs = countryHubs[country] ?? []
        let known = hubs.compactMap { airport($0) }
        let rest = airports
            .filter { $0.country?.uppercased() == country && $0.scheduled && $0.size == .large && !hubs.contains($0.code) }
            .sorted { $0.code < $1.code }
        return Array((known + rest).prefix(limit))
    }

    /// Main international gateways, so "Italy" means Rome and Milan first.
    private static let countryHubs: [String: [String]] = [
        "US": ["JFK", "LAX", "ORD", "ATL"], "CA": ["YYZ", "YVR", "YUL"], "MX": ["MEX", "CUN", "GDL"],
        "IT": ["FCO", "MXP", "VCE", "NAP"], "IS": ["KEF"], "JP": ["HND", "NRT", "KIX"], "FR": ["CDG", "ORY", "NCE"],
        "ES": ["MAD", "BCN", "AGP"], "DE": ["FRA", "MUC", "BER"], "GB": ["LHR", "LGW", "MAN"], "PT": ["LIS", "OPO"],
        "GR": ["ATH"], "NL": ["AMS"], "IE": ["DUB"], "CH": ["ZRH", "GVA"], "AT": ["VIE"], "DK": ["CPH"],
        "NO": ["OSL"], "SE": ["ARN"], "FI": ["HEL"], "BE": ["BRU"], "CZ": ["PRG"], "HU": ["BUD"], "PL": ["WAW", "KRK"],
        "HR": ["ZAG", "SPU", "DBV"], "TR": ["IST"], "AE": ["DXB", "AUH"], "TH": ["BKK", "HKT"], "SG": ["SIN"],
        "KR": ["ICN"], "CN": ["PEK", "PVG", "CAN"], "HK": ["HKG"], "TW": ["TPE"], "VN": ["SGN", "HAN"],
        "ID": ["CGK", "DPS"], "PH": ["MNL"], "IN": ["DEL", "BOM"], "AU": ["SYD", "MEL", "BNE"], "NZ": ["AKL"],
        "BR": ["GRU", "GIG"], "AR": ["EZE"], "CO": ["BOG", "MDE"], "PE": ["LIM"], "CL": ["SCL"], "CR": ["SJO", "LIR"],
        "ZA": ["JNB", "CPT"], "MA": ["RAK", "CMN"], "EG": ["CAI"],
    ]

    private static func load(_ name: String, columns: Int) -> [[String]] {
        guard let url = Bundle.module.url(forResource: name, withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return text.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let parts = line.split(separator: ",", maxSplits: columns - 1, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
            return parts.count == columns ? parts : nil
        }
    }
}
