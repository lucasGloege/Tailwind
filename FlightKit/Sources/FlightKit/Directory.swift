import Foundation

public struct Airport: Hashable, Sendable, Identifiable {
    public var code: String
    public var name: String
    public var id: String { code }
}

public struct Airline: Hashable, Sendable, Identifiable {
    public var code: String
    public var name: String
    public var id: String { code }
}

/// Airport and airline names bundled from fli's data files.
public enum Directory {
    public static let airports: [Airport] = load("airports").map { Airport(code: $0.0, name: $0.1) }
    public static let airlines: [Airline] = load("airlines").map { Airline(code: $0.0, name: $0.1) }

    private static let airportsByCode = Dictionary(airports.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })
    private static let airlinesByCode = Dictionary(airlines.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })

    public static func airport(_ code: String) -> Airport? { airportsByCode[code.uppercased()] }
    public static func airline(_ code: String) -> Airline? { airlinesByCode[code.uppercased()] }

    /// Simple search for autocomplete: exact code first, then name matches.
    public static func searchAirports(_ text: String, limit: Int = 20) -> [Airport] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let upper = q.uppercased()
        var results: [Airport] = []
        if let exact = airport(upper) { results.append(exact) }
        for a in airports where a.code != upper {
            if a.code.hasPrefix(upper) || a.name.localizedCaseInsensitiveContains(q) {
                results.append(a)
                if results.count >= limit { break }
            }
        }
        return results
    }

    private static func load(_ name: String) -> [(String, String)] {
        guard let url = Bundle.module.url(forResource: name, withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return text.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let parts = line.split(separator: ",", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let name = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            return (String(parts[0]), name)
        }
    }
}
