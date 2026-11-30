import Foundation

/// A loosely-typed JSON value. Google's payload is deeply nested arrays with
/// positional meaning, so we walk it with safe index lookups instead of
/// Codable models.
indirect enum JSON: Decodable, Hashable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(Int.self) {
            self = .int(v)
        } else if let v = try? c.decode(Double.self) {
            self = .double(v)
        } else if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode([JSON].self) {
            self = .array(v)
        } else if let v = try? c.decode([String: JSON].self) {
            self = .object(v)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown JSON value")
        }
    }

    static func parse(_ text: String) -> JSON? {
        try? JSONDecoder().decode(JSON.self, from: Data(text.utf8))
    }

    /// Safe positional lookup — `nil` when not an array or out of range.
    subscript(_ index: Int) -> JSON? {
        guard case let .array(items) = self, items.indices.contains(index) else { return nil }
        return items[index]
    }

    var array: [JSON]? {
        if case let .array(v) = self { return v }
        return nil
    }

    /// Integer value (never a bool).
    var int: Int? {
        switch self {
        case let .int(v): return v
        case let .double(v) where v == v.rounded() && abs(v) < 1e15: return Int(v)
        default: return nil
        }
    }

    var number: Double? {
        switch self {
        case let .int(v): return Double(v)
        case let .double(v): return v
        default: return nil
        }
    }

    /// Non-empty string.
    var string: String? {
        if case let .string(v) = self, !v.isEmpty { return v }
        return nil
    }

    var bool: Bool? {
        if case let .bool(v) = self { return v }
        return nil
    }

    var isNull: Bool { self == .null }
}
