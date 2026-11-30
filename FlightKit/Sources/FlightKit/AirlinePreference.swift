import Foundation

/// How much more you'll pay to fly your preferred airlines.
public enum PremiumTolerance: Hashable, Sendable, Codable {
    /// Up to this many currency units more (e.g. $50).
    case amount(Double)
    /// Up to this percentage more (e.g. 15 = 15%).
    case percent(Double)

    /// The most you'd pay for a preferred flight when the cheapest is `cheapest`.
    public func ceiling(over cheapest: Double) -> Double {
        switch self {
        case let .amount(v): return cheapest + max(v, 0)
        case let .percent(p): return cheapest * (1 + max(p, 0) / 100)
        }
    }
}

public struct AirlinePreference: Hashable, Sendable, Codable {
    /// IATA codes of airlines you prefer.
    public var airlines: Set<String>
    public var tolerance: PremiumTolerance

    public init(airlines: Set<String> = [], tolerance: PremiumTolerance = .amount(50)) {
        self.airlines = airlines
        self.tolerance = tolerance
    }

    /// Every leg is flown (marketed) by a preferred airline.
    public func isPreferred(_ flight: Flight) -> Bool {
        !airlines.isEmpty && !flight.legs.isEmpty && flight.legs.allSatisfy { airlines.contains($0.airlineCode) }
    }
}

public struct RankedFlight: Hashable, Sendable, Identifiable {
    public var flight: Flight
    /// On a preferred airline.
    public var isPreferred: Bool
    /// Preferred and within tolerance of the cheapest fare, so moved to the top.
    public var isBoosted: Bool
    /// How much more than the cheapest fare (only for boosted flights that cost more).
    public var premium: Double?

    public var id: String { flight.id }
}

extension Array where Element == Flight {
    /// Cheapest-first, except preferred-airline flights within your tolerance
    /// of the cheapest fare come first (cheapest of those first).
    public func rankedCheapest(with preference: AirlinePreference) -> [RankedFlight] {
        let sorted = self.sorted { a, b in
            switch (a.price, b.price) {
            case let (x?, y?): return x != y ? x < y : a.googleRank < b.googleRank
            case (nil, _?): return false
            case (_?, nil): return true
            default: return a.googleRank < b.googleRank
            }
        }
        guard let cheapest = sorted.first?.price else {
            return sorted.map { RankedFlight(flight: $0, isPreferred: preference.isPreferred($0), isBoosted: false, premium: nil) }
        }
        let ceiling = preference.tolerance.ceiling(over: cheapest)

        var boosted: [RankedFlight] = []
        var rest: [RankedFlight] = []
        for f in sorted {
            let preferred = preference.isPreferred(f)
            if preferred, let p = f.price, p <= ceiling {
                boosted.append(RankedFlight(flight: f, isPreferred: true, isBoosted: true, premium: p > cheapest ? p - cheapest : nil))
            } else {
                rest.append(RankedFlight(flight: f, isPreferred: preferred, isBoosted: false, premium: nil))
            }
        }
        return boosted + rest
    }

    /// Google's order, tagged with preference info (no reordering).
    public func rankedBest(with preference: AirlinePreference) -> [RankedFlight] {
        sorted { $0.googleRank < $1.googleRank }
            .map { RankedFlight(flight: $0, isPreferred: preference.isPreferred($0), isBoosted: false, premium: nil) }
    }
}
