import FlightKit
import SwiftUI
import UIKit

// MARK: - Geometry

// Great-circle math and the route model behind the trip map.

/// A point on Earth in degrees.
struct GeoPoint: Hashable {
    var lon: Double
    var lat: Double

    init(lon: Double, lat: Double) {
        self.lon = lon
        self.lat = lat
    }

    init?(airport code: String) {
        guard let a = Directory.airport(code), let lat = a.latitude, let lon = a.longitude else { return nil }
        self.init(lon: lon, lat: lat)
    }

    var unit: SIMD3<Double> {
        let l = lon * .pi / 180, p = lat * .pi / 180
        return SIMD3(cos(p) * cos(l), cos(p) * sin(l), sin(p))
    }

    init(unit v: SIMD3<Double>) {
        let n = v / (v * v).sum().squareRoot()
        self.init(lon: atan2(n.y, n.x) * 180 / .pi, lat: asin(max(-1, min(1, n.z))) * 180 / .pi)
    }

    /// Central angle to another point, in radians.
    func angle(to other: GeoPoint) -> Double {
        let d = (unit * other.unit).sum()
        return acos(max(-1, min(1, d)))
    }

    /// Great-circle distance in statute miles.
    func miles(to other: GeoPoint) -> Double { angle(to: other) * 3958.8 }

    /// `count + 1` points along the great circle to `other`.
    func greatCircle(to other: GeoPoint, count: Int = 96) -> [GeoPoint] {
        let a = unit, b = other.unit
        let omega = angle(to: other)
        guard omega > 1e-6 else { return [self, other] }
        return (0...count).map { i in
            let t = Double(i) / Double(count)
            let s1 = sin((1 - t) * omega) / sin(omega)
            let s2 = sin(t * omega) / sin(omega)
            return GeoPoint(unit: a * s1 + b * s2)
        }
    }
}

// MARK: - Route model

/// What the map draws: the outbound legs (solid) and return legs (dashed).
struct ChartRoute: Equatable {
    var outbound: [GeoPoint]
    var returning: [GeoPoint]
    var stops: [GeoPoint]
    var origin: (code: String, city: String, point: GeoPoint)?
    var destination: (code: String, city: String, point: GeoPoint)?

    static func == (a: ChartRoute, b: ChartRoute) -> Bool {
        a.outbound == b.outbound && a.returning == b.returning
    }

    init(flights: [Flight]) {
        func path(_ flight: Flight?) -> (line: [GeoPoint], stops: [GeoPoint]) {
            guard let flight else { return ([], []) }
            var codes = [flight.legs.first?.departureAirport ?? flight.origin ?? ""]
            codes += flight.legs.map(\.arrivalAirport)
            let points = codes.compactMap { GeoPoint(airport: $0) }
            var line: [GeoPoint] = []
            for (a, b) in zip(points, points.dropFirst()) {
                let seg = a.greatCircle(to: b, count: max(8, Int(a.angle(to: b) * 120)))
                line += line.isEmpty ? seg : Array(seg.dropFirst())
            }
            return (line, Array(points.dropFirst().dropLast()))
        }
        let out = path(flights.first)
        let back: (line: [GeoPoint], stops: [GeoPoint]) = flights.count > 1 ? path(flights.last) : (line: [], stops: [])
        outbound = out.line
        returning = back.line
        stops = out.stops + back.stops

        if let code = flights.first?.origin, let p = GeoPoint(airport: code) {
            origin = (code, Directory.airport(code)?.city ?? code, p)
        }
        if let code = flights.first?.destination, let p = GeoPoint(airport: code) {
            destination = (code, Directory.airport(code)?.city ?? code, p)
        }
    }

    var isEmpty: Bool { outbound.count < 2 }

    /// Great-circle miles between the endpoints.
    var miles: Double? {
        guard let o = origin?.point, let d = destination?.point else { return nil }
        return o.miles(to: d)
    }
}

extension Livery {
    /// The airline's color, lifted so it reads as a line on the dark chart.
    static func routeColor(for code: String) -> Color {
        let ui = UIColor(accent(for: code))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        guard lum < 0.38 else { return Color(ui) }
        let mix = min(0.6, (0.38 - lum) * 1.6 + 0.2)
        return Color(red: r + (1 - r) * mix, green: g + (1 - g) * mix, blue: b + (1 - b) * mix)
    }
}
