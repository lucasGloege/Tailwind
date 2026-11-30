import SwiftUI

/// Airline color as a material: crisp geometric bands inspired by each
/// airline's tail art (not traced from it), with the real logo on top.
///
/// About 30 airlines are hand-designed; every other airline gets a two-tone
/// livery generated from its brand color.
enum Livery {
    enum Pattern {
        /// Angled wedge on the trailing edge (Delta, Qantas, LATAM).
        case wedge(base: UInt32, main: UInt32, shade: UInt32)
        /// Overlapping circles sweeping up from a corner (KLM, Cathay).
        case sweep(base: UInt32, light: UInt32, lighter: UInt32, deep: UInt32)
        /// A ring the logo sits in, plus a band along the bottom (Lufthansa, JAL, Turkish).
        case roundel(base: UInt32, accent: UInt32)
        /// Concentric arcs from a corner (United, ANA, Aeroméxico).
        case arcs(base: UInt32, colors: [UInt32])
        /// Two waves rising along the bottom (Alaska, Hawaiian, Qatar, Singapore).
        case waves(base: UInt32, mid: UInt32, top: UInt32)
        /// Two diagonal slashes (Southwest, American, TAP, Iberia, Virgin).
        case slash(base: UInt32, a: UInt32, b: UInt32)
        /// A field of squares (JetBlue).
        case pixels(base: UInt32, dot: UInt32)
        /// A curved ribbon (British Airways).
        case ribbon(base: UInt32, a: UInt32, b: UInt32)
        /// Two thin pinstripes (Air France).
        case pinstripe(base: UInt32, a: UInt32, b: UInt32)
        /// Vertical bars on the trailing edge (Emirates, Swiss).
        case bars(base: UInt32, a: UInt32, b: UInt32)
    }

    struct Design {
        let pattern: Pattern
        /// Where the logo badge sits, as a fraction of the livery's size.
        var logoAnchor = UnitPoint(x: 0.84, y: 0.32)
        /// Light liveries get dark text on top.
        var isLight = false
    }

    // MARK: Table

    private static let designs: [String: Design] = [
        // North America
        "DL": Design(pattern: .wedge(base: 0x0B1E3F, main: 0xC8102E, shade: 0x8E0C21), logoAnchor: UnitPoint(x: 0.88, y: 0.3)),
        "UA": Design(pattern: .arcs(base: 0x0B2343, colors: [0x2E7BD6, 0x1E5BA8, 0x174A8C, 0x123A6E]), logoAnchor: UnitPoint(x: 0.8, y: 0.3)),
        "AA": Design(pattern: .slash(base: 0xB9C0C5, a: 0x0078D2, b: 0xC30019), logoAnchor: UnitPoint(x: 0.22, y: 0.32), isLight: true),
        "WN": Design(pattern: .slash(base: 0x304CB2, a: 0xE21D38, b: 0xFFBF27), logoAnchor: UnitPoint(x: 0.22, y: 0.32)),
        "AS": Design(pattern: .waves(base: 0x01426A, mid: 0x0074C8, top: 0x48C2C5)),
        "B6": Design(pattern: .pixels(base: 0x003876, dot: 0x4A90E2), logoAnchor: UnitPoint(x: 0.22, y: 0.32)),
        "HA": Design(pattern: .waves(base: 0x3B1A5C, mid: 0x5B2C82, top: 0xD6286E)),
        "NK": Design(pattern: .slash(base: 0x1C1C1C, a: 0xFFE600, b: 0xFFF59D), logoAnchor: UnitPoint(x: 0.22, y: 0.32)),
        "F9": Design(pattern: .waves(base: 0x0B3D2A, mid: 0x00754A, top: 0x7BC143)),
        "AC": Design(pattern: .wedge(base: 0x1C1C1C, main: 0xD22630, shade: 0x9E1B24), logoAnchor: UnitPoint(x: 0.88, y: 0.3)),
        "AM": Design(pattern: .arcs(base: 0x0B2343, colors: [0x6A7B99, 0x4C5E7E, 0x34466A, 0x22345A]), logoAnchor: UnitPoint(x: 0.8, y: 0.3)),
        // Europe
        "LH": Design(pattern: .roundel(base: 0x05164D, accent: 0xFFAD00), logoAnchor: UnitPoint(x: 0.8, y: 0.42)),
        "KL": Design(pattern: .sweep(base: 0x00A1DE, light: 0x38B6EA, lighter: 0x7FD3F5, deep: 0x0084C2), logoAnchor: UnitPoint(x: 0.84, y: 0.3)),
        "AF": Design(pattern: .pinstripe(base: 0xF4F5F7, a: 0x002157, b: 0xE1001A), logoAnchor: UnitPoint(x: 0.24, y: 0.32), isLight: true),
        "BA": Design(pattern: .ribbon(base: 0xEDEFF2, a: 0xC8102E, b: 0x1A2B5F), logoAnchor: UnitPoint(x: 0.84, y: 0.28), isLight: true),
        "VS": Design(pattern: .slash(base: 0x3B0A2A, a: 0xDA0530, b: 0x8E1F5B), logoAnchor: UnitPoint(x: 0.22, y: 0.32)),
        "IB": Design(pattern: .slash(base: 0xF4F5F7, a: 0xD7192D, b: 0xFFCC00), logoAnchor: UnitPoint(x: 0.22, y: 0.32), isLight: true),
        "LX": Design(pattern: .bars(base: 0x1C1C1C, a: 0xFFFFFF, b: 0xE2001A)),
        "TP": Design(pattern: .slash(base: 0xF4F5F7, a: 0xDF0A0A, b: 0x00A651), logoAnchor: UnitPoint(x: 0.22, y: 0.32), isLight: true),
        "TK": Design(pattern: .roundel(base: 0xC70A0C, accent: 0xFFFFFF), logoAnchor: UnitPoint(x: 0.8, y: 0.42)),
        "SK": Design(pattern: .waves(base: 0x000066, mid: 0x1D3C8F, top: 0xB0BEDC)),
        "AY": Design(pattern: .sweep(base: 0x0B1560, light: 0x1E3A8A, lighter: 0x3B6FD4, deep: 0x060C3A)),
        // Middle East, Asia-Pacific, Latin America
        "EK": Design(pattern: .bars(base: 0xE8E1D3, a: 0x118847, b: 0xD71921), logoAnchor: UnitPoint(x: 0.26, y: 0.32), isLight: true),
        "QR": Design(pattern: .waves(base: 0x3A0420, mid: 0x5C0632, top: 0x9A8C98)),
        "SQ": Design(pattern: .waves(base: 0x1D2E5C, mid: 0x2A417A, top: 0xF2A900)),
        "CX": Design(pattern: .sweep(base: 0x006564, light: 0x1A7F7D, lighter: 0x4FA9A6, deep: 0x004746)),
        "NH": Design(pattern: .arcs(base: 0x0C2A5E, colors: [0x2E7BD6, 0x13448F, 0x0E3672, 0x0A2A5E]), logoAnchor: UnitPoint(x: 0.8, y: 0.3)),
        "JL": Design(pattern: .roundel(base: 0xF4F5F7, accent: 0xCC0000), logoAnchor: UnitPoint(x: 0.8, y: 0.42), isLight: true),
        "QF": Design(pattern: .wedge(base: 0x1C1C1C, main: 0xE40000, shade: 0xA30000), logoAnchor: UnitPoint(x: 0.88, y: 0.3)),
        "LA": Design(pattern: .wedge(base: 0x1B0088, main: 0xE8114B, shade: 0xA80D38), logoAnchor: UnitPoint(x: 0.88, y: 0.3)),
        "AV": Design(pattern: .slash(base: 0x1C1C1C, a: 0xDA291C, b: 0x9E1D14), logoAnchor: UnitPoint(x: 0.22, y: 0.32)),
    ]

    static func design(for code: String) -> Design {
        if let d = designs[code] { return d }
        let brand = AirlineBrand.hex(for: code) ?? 0x47474F
        return Design(pattern: .wedge(base: darken(brand, 0.45), main: brand, shade: darken(brand, 0.75)),
                      logoAnchor: UnitPoint(x: 0.88, y: 0.3))
    }

    /// Text color that reads on top of this airline's livery.
    static func foreground(for code: String) -> Color {
        design(for: code).isLight ? Theme.ink : .white
    }

    /// The color a single stripe or bar should use for this airline.
    static func accent(for code: String) -> Color {
        switch design(for: code).pattern {
        case let .wedge(_, main, _): Color(hex: main)
        case let .sweep(base, _, _, _): Color(hex: base)
        case let .roundel(base, accent): Color(hex: base == 0xF4F5F7 ? accent : (accent == 0xFFFFFF ? base : accent))
        case let .arcs(_, colors): Color(hex: colors.first ?? 0x2E7BD6)
        case let .waves(_, mid, _): Color(hex: mid)
        case let .slash(_, a, _): Color(hex: a)
        case let .pixels(base, _): Color(hex: base == 0x003876 ? 0x2F65C8 : base)
        case let .ribbon(_, a, _): Color(hex: a)
        case let .pinstripe(_, a, _): Color(hex: a)
        case let .bars(_, _, b): Color(hex: b)
        }
    }

    private static func darken(_ hex: UInt32, _ factor: Double) -> UInt32 {
        let r = UInt32(Double((hex >> 16) & 0xFF) * factor)
        let g = UInt32(Double((hex >> 8) & 0xFF) * factor)
        let b = UInt32(Double(hex & 0xFF) * factor)
        return (r << 16) | (g << 8) | b
    }

    // MARK: Drawing

    static func draw(_ pattern: Pattern, in ctx: GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height
        func fill(_ path: Path, _ hex: UInt32, _ opacity: Double = 1) {
            ctx.fill(path, with: .color(Color(hex: hex).opacity(opacity)))
        }
        func poly(_ points: [(CGFloat, CGFloat)]) -> Path {
            Path { p in
                p.addLines(points.map { CGPoint(x: $0.0 * w, y: $0.1 * h) })
                p.closeSubpath()
            }
        }
        func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }
        let all = Path(CGRect(origin: .zero, size: size))

        switch pattern {
        case let .wedge(base, main, shade):
            fill(all, base)
            fill(poly([(0.38, 1), (0.80, 0), (1, 0), (1, 1)]), main)
            fill(poly([(0.80, 0), (1, 0), (1, 0.58)]), shade)
            fill(poly([(0.30, 1), (0.34, 1), (0.76, 0), (0.72, 0)]), 0xFFFFFF, 0.14)

        case let .sweep(base, light, lighter, deep):
            fill(all, base)
            fill(circle(w * 1.05, h * 1.45, w * 0.78), light)
            fill(circle(w * 1.05, h * 1.45, w * 0.56), lighter)
            fill(circle(-w * 0.15, -h * 0.7, w * 0.5), deep)

        case let .roundel(base, accent):
            fill(all, base)
            fill(Path(CGRect(x: 0, y: h * 0.93, width: w, height: h * 0.07)), accent)
            let r = min(w, h) * 0.3
            ctx.stroke(circle(w * 0.8, h * 0.42, r), with: .color(Color(hex: accent)), lineWidth: max(2, r * 0.12))

        case let .arcs(base, colors):
            fill(all, base)
            for (i, c) in colors.enumerated() {
                let r = h * (0.35 + CGFloat(i) * 0.25)
                ctx.stroke(circle(w * 0.95, h * 1.05, r), with: .color(Color(hex: c)), lineWidth: h * 0.07)
            }

        case let .waves(base, mid, top):
            fill(all, base)
            fill(Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.78))
                p.addQuadCurve(to: CGPoint(x: w, y: h * 0.55), control: CGPoint(x: w * 0.5, y: h * 0.35))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }, mid)
            fill(Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.92))
                p.addQuadCurve(to: CGPoint(x: w, y: h * 0.78), control: CGPoint(x: w * 0.55, y: h * 0.6))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }, top)

        case let .slash(base, a, b):
            fill(all, base)
            fill(poly([(0.40, 1), (0.75, 0), (0.88, 0), (0.53, 1)]), a)
            fill(poly([(0.53, 1), (0.88, 0), (1, 0), (1, 0.1), (0.66, 1)]), b)

        case let .pixels(base, dot):
            fill(all, base)
            let s = min(w * 0.07, h * 0.16)
            for i in 0..<16 {
                let x = w * (0.5 + CGFloat(i % 4) * 0.12)
                let y = h * (0.12 + CGFloat(i / 4) * 0.22)
                fill(Path(CGRect(x: x, y: y, width: s, height: s)), dot, 0.35 + Double(i % 3) * 0.2)
            }

        case let .ribbon(base, a, b):
            fill(all, base)
            fill(Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.7))
                p.addQuadCurve(to: CGPoint(x: w, y: h * 0.35), control: CGPoint(x: w * 0.5, y: h * 0.95))
                p.addLine(to: CGPoint(x: w, y: h * 0.5))
                p.addQuadCurve(to: CGPoint(x: 0, y: h * 0.82), control: CGPoint(x: w * 0.5, y: h * 1.05))
                p.closeSubpath()
            }, a)
            fill(Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.82))
                p.addQuadCurve(to: CGPoint(x: w, y: h * 0.5), control: CGPoint(x: w * 0.5, y: h * 1.05))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }, b)

        case let .pinstripe(base, a, b):
            fill(all, base)
            fill(poly([(0.55, 1), (0.85, 0), (0.90, 0), (0.60, 1)]), a)
            fill(poly([(0.65, 1), (0.95, 0), (1, 0), (0.70, 1)]), b)

        case let .bars(base, a, b):
            fill(all, base)
            fill(Path(CGRect(x: w * 0.62, y: 0, width: w * 0.12, height: h)), a)
            fill(Path(CGRect(x: w * 0.74, y: 0, width: w * 0.26, height: h)), b)
        }
    }
}

/// An airline's livery, sized to fill its frame, with the logo badge on top.
struct LiveryView: View {
    let code: String
    var showsLogo = true
    var logoSize: CGFloat? = nil

    var body: some View {
        let design = Livery.design(for: code)
        GeometryReader { geo in
            let size = geo.size
            let logo = logoSize ?? min(32, max(20, min(size.width, size.height) * 0.3))
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in Livery.draw(design.pattern, in: ctx, size: size) }
                if showsLogo {
                    AirlineLogo(code: code, size: logo)
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                        .position(x: size.width * design.logoAnchor.x, y: size.height * design.logoAnchor.y)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A small square for a flight row: the livery with the logo centered.
/// Two airlines split the square on the diagonal.
struct LiveryChip: View {
    let codes: [String]
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            if let first = codes.first {
                LiveryView(code: first, showsLogo: false)
                if codes.count > 1 {
                    LiveryView(code: codes[1], showsLogo: false)
                        .clipShape(DiagonalHalf())
                }
                AirlineLogo(code: first, size: size * 0.62)
            } else {
                Theme.raised
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        .accessibilityHidden(true)
    }

    /// The bottom-right triangle.
    private struct DiagonalHalf: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                p.closeSubpath()
            }
        }
    }
}

/// A thin bar of airline colors, one segment per airline.
struct LiveryStripe: View {
    let codes: [String]
    var height: CGFloat = 5

    var body: some View {
        HStack(spacing: 0) {
            if codes.isEmpty {
                Theme.accent
            } else {
                ForEach(codes, id: \.self) { code in
                    Livery.accent(for: code)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
