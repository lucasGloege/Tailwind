import CoreLocation
import FlightKit
import Foundation
import MapKit

// MARK: - Places

/// Turns "Raleigh", "RDU", "Italy", "JFK, New York" or a town with no
/// airport ("Cary, North Carolina") into airport codes. Shared by Ask and
/// the Search airport picker, so a fix in one fixes the other.
enum PlaceResolver {
    struct Place {
        var codes: [String]
        var name: String
        /// Said to the traveler when the place has no airport of its own.
        var note: String?
    }

    private static let aliases: [String: String] = [
        "usa": "US", "us": "US", "united states": "US", "america": "US",
        "uk": "GB", "england": "GB", "scotland": "GB", "britain": "GB", "great britain": "GB", "united kingdom": "GB",
        "holland": "NL", "the netherlands": "NL", "korea": "KR", "south korea": "KR", "czechia": "CZ",
        "uae": "AE", "dubai": "", "hawaii": "",
    ]

    /// `nearest` looks a town up on the map when it has no airport. Off for
    /// origins: "from California" should fall back to your home airports,
    /// not the airport nearest the middle of the state.
    static func resolve(_ raw: String, nearest: Bool = true) async -> Place? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        if let place = fromDirectory(text) { return place }

        // "ORD, Chicago", "Portland, Oregon" or "MEXICO CITY, MEXICO": the
        // model likes to add a code, and sometimes a wrong one ("MKL, New
        // Orleans"), so the place's name wins and the code is the fallback.
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let isCode = { (s: String) in s.count == 3 && s == s.uppercased() && s.allSatisfy(\.isLetter) }
        for part in parts where parts.count > 1 && !isCode(part) {
            if let place = fromDirectory(part) { return place }
        }
        if let code = parts.first(where: isCode), let place = fromDirectory(code) { return place }

        // A town with no airport: find it on the map, then the airports
        // people fly into to get there.
        if nearest, let place = await nearestAirports(to: text) { return place }

        // Last resort: a close match in the airport list ("Fort Lauderdale").
        let first = parts.first ?? text
        if let airport = Directory.searchAirports(first, limit: 1).first(where: \.scheduled),
           airport.city?.lowercased().hasPrefix(first.lowercased()) == true {
            return Place(codes: [airport.code], name: airport.city ?? airport.code)
        }
        return nil
    }

    /// Codes, countries and cities that are in the airport list as typed.
    private static func fromDirectory(_ text: String) -> Place? {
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

        // Cities with several airports people mean together (Paris → CDG
        // and ORY, Tokyo → HND and NRT).
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) }
        // "New York City", "NYC", "LA"… name the metro too.
        let nicknames = ["nyc": "new york", "new york city": "new york", "la": "los angeles", "sf": "san francisco bay area",
                         "bay area": "san francisco bay area", "dc": "washington", "washington dc": "washington", "washington, dc": "washington"]
        let wantedMetro = nicknames[fold(text)] ?? fold(text)
        if let metro = Directory.metros.first(where: { fold($0.name) == wantedMetro }) {
            return Place(codes: metro.codes, name: metro.name)
        }

        // City: every big airport in that city (London → LHR, LGW, …), or
        // the one airport named for it. Only exact city names: a loose match
        // turned "Cary" into Calvi.
        let wanted = fold(text)
        let matches = Directory.searchAirports(text, limit: 20).filter { airport in
            guard airport.scheduled, let city = airport.city.map({ fold(cityName($0)) }) else { return false }
            // "Raleigh" matches "Raleigh/Durham" too.
            return city == wanted || city.components(separatedBy: CharacterSet(charactersIn: "/-")).map { $0.trimmingCharacters(in: .whitespaces) }.contains(wanted)
        }
        let large = matches.filter { $0.size == .large }
        if let pick = (large.isEmpty ? Array(matches.prefix(1)) : Array(large.prefix(3))).nilIfEmpty {
            return Place(codes: pick.map(\.code), name: pick[0].city.map(cityName) ?? text)
        }
        return nil
    }

    /// "Paris (Orly  Val-de-Marne)" → "Paris": the list puts the suburb in
    /// brackets.
    static func cityName(_ city: String) -> String {
        guard let open = city.firstIndex(of: "(") else { return city }
        let name = city[..<open].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? city : name
    }

    private static func nearestAirports(to text: String) async -> Place? {
        // Named as typed ("Disneyland", not the map's "Disneyland Dr").
        let typed = text.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? text
        // Towns and addresses first; then the map's search, which also
        // knows lakes, parks and landmarks (the geocoder found no "Lake
        // Tahoe"). Places before businesses: a nearby shop called "Banff"
        // shouldn't win over the town.
        if let request = MKGeocodingRequest(addressString: text),
           let item = try? await request.mapItems.first {
            return near(item.location.coordinate, name: typed)
        }
        for types in [MKLocalSearch.ResultType.address, .pointOfInterest] {
            let search = MKLocalSearch.Request()
            search.naturalLanguageQuery = text
            search.resultTypes = types
            if let item = try? await MKLocalSearch(request: search).start().mapItems.first {
                return near(item.location.coordinate, name: typed)
            }
        }
        return nil
    }

    /// The airports people fly into to reach a spot on the map. `nil` when
    /// none are close enough. `note` is set when the spot isn't the
    /// airport's own city ("Lake Tahoe has no airport of its own…").
    static func near(_ spot: CLLocationCoordinate2D, name town: String) -> Place? {
        let airports = Directory.airportsNear(latitude: spot.latitude, longitude: spot.longitude)
        guard let main = airports.first else { return nil }
        let airportName = main.city.map(cityName) ?? main.code
        // The town is the airport's city after all (a spelling the list
        // didn't have): no need to explain.
        if airportName.localizedCaseInsensitiveContains(town) {
            return Place(codes: airports.map(\.code), name: airportName)
        }
        var note = "\(town) has no airport of its own; the nearest is \(airportName) (\(main.code))"
        if let airport = GeoPoint(main) {
            let miles = GeoPoint(lon: spot.longitude, lat: spot.latitude).miles(to: airport)
            note += ", about \(Int(miles.rounded())) miles away"
        }
        note += ". These are flights to \(main.code)."
        return Place(codes: airports.map(\.code), name: "\(town) (\(main.code))", note: note)
    }

    // MARK: For the airport picker

    /// Countries (and Hawaii) whose name starts with what was typed, with
    /// their main airports: "ital" → Italy · FCO, MXP, VCE, NAP.
    /// Every two-letter region with its English name, lowercased, made once
    /// (looking up ~250 names on every keystroke was slow).
    private static let regionNames: [(iso: String, name: String)] = {
        let english = Locale(identifier: "en_US")
        return Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 }.compactMap { id in
            english.localizedString(forRegionCode: id).map { (id, $0.lowercased()) }
        }
    }()

    static func countries(matching text: String, limit: Int = 2) -> [Place] {
        let lower = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard lower.count >= 3 else { return [] }
        var places: [Place] = []
        if "hawaii".hasPrefix(lower) { places.append(Place(codes: ["HNL", "OGG", "KOA", "LIH"], name: "Hawaii")) }
        let english = Locale(identifier: "en_US")
        var seen = Set<String>()
        let aliasHits = aliases.filter { $0.key.hasPrefix(lower) && !$0.value.isEmpty }.map(\.value)
        let nameHits = regionNames.filter { $0.name.hasPrefix(lower) }.map(\.iso)
        for iso in aliasHits + nameHits.sorted() where seen.insert(iso).inserted && places.count < limit {
            let airports = Directory.majorAirports(inCountry: iso)
            guard airports.count > 1, let name = english.localizedString(forRegionCode: iso) else { continue }
            places.append(Place(codes: airports.map(\.code), name: name))
        }
        return places
    }

    /// Cities with more than one airport, found from the airport list:
    /// "hou" → Houston · IAH, HOU. Covers cities the fixed metro list
    /// doesn't.
    static func cities(matching text: String) -> [Place] {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) }
        let wanted = fold(text.trimmingCharacters(in: .whitespaces))
        guard wanted.count >= 3 else { return [] }
        let airports = Directory.searchAirports(text, limit: 60).filter { a in
            a.scheduled && a.size != .small && a.city.map { fold($0).hasPrefix(wanted) } == true
        }
        let byCity = Dictionary(grouping: airports) { $0.city ?? "" }
        return byCity.compactMap { city, group -> Place? in
            guard group.count > 1 else { return nil }
            let ranked = group.sorted { ($0.size == .large ? 0 : 1, $0.code) < ($1.size == .large ? 0 : 1, $1.code) }
            return Place(codes: ranked.prefix(4).map(\.code), name: city)
        }
        .sorted { $0.name < $1.name }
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

private extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

