import FlightKit
import SwiftUI

/// Brand colors for major airlines; everyone else gets a neutral tile.
enum AirlineBrand {
    /// Curated "popular" airlines, in display order, with brand color hex.
    static let popular: [(code: String, hex: UInt32)] = [
        // North America
        ("AA", 0x0078D2), ("DL", 0xC8102E), ("UA", 0x005DAA), ("WN", 0x304CB2),
        ("AS", 0x01426A), ("B6", 0x003876), ("HA", 0x5B2C82), ("NK", 0xFFE600),
        ("F9", 0x00754A), ("G4", 0xF2A900), ("SY", 0xF37021), ("AC", 0xD22630),
        ("WS", 0x00A1E0), ("AM", 0x0B2343), ("Y4", 0xA6007E),
        // Europe
        ("BA", 0x075AAA), ("VS", 0xDA0530), ("LH", 0x05164D), ("AF", 0x002157),
        ("KL", 0x00A1DE), ("IB", 0xD7192D), ("LX", 0xE2001A), ("OS", 0xE30613),
        ("SK", 0x000099), ("AY", 0x0B1560), ("EI", 0x006272), ("TP", 0x00965E),
        ("FR", 0x073590), ("U2", 0xFF6600), ("W6", 0xC6007E), ("TK", 0xC70A0C),
        // Middle East / Africa
        ("EK", 0xD71921), ("QR", 0x5C0632), ("EY", 0xBD8B13), ("ET", 0x078930),
        // Asia-Pacific
        ("SQ", 0x1D2E5C), ("CX", 0x006564), ("NH", 0x13448F), ("JL", 0xCC0000),
        ("KE", 0x154D9E), ("QF", 0xE40000), ("NZ", 0x1C1C1C), ("AI", 0xC8102E),
        // Latin America
        ("LA", 0x1B0088), ("AV", 0xDA291C), ("CM", 0x003F87),
    ]

    private static let colorsByCode: [String: UInt32] = Dictionary(popular.map { ($0.code, $0.hex) }, uniquingKeysWith: { a, _ in a })

    static func hex(for code: String) -> UInt32? { colorsByCode[code] }

    static func color(for code: String) -> Color {
        colorsByCode[code].map { Color(hex: $0) } ?? Color(white: 0.28)
    }

    /// Black text on light brand colors (Spirit yellow etc.), white otherwise.
    static func textColor(for code: String) -> Color {
        guard let hex = colorsByCode[code] else { return .white }
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.65 ? .black : .white
    }

    /// Google Flights' public airline logo images (unofficial; may change).
    static func logoURL(for code: String) -> URL? {
        URL(string: "https://www.gstatic.com/flights/airline_logos/70px/\(code).png")
    }

    static func name(for code: String) -> String {
        Directory.airline(code)?.name ?? code
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// The airline's logo on a white rounded square; falls back to its code.
struct AirlineLogo: View {
    let code: String
    var size: CGFloat = 36

    var body: some View {
        AsyncImage(url: AirlineBrand.logoURL(for: code)) { phase in
            switch phase {
            case let .success(image):
                image.resizable().scaledToFit().padding(size * 0.12)
            default:
                Text(code)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(AirlineBrand.color(for: code))
            }
        }
        .frame(width: size, height: size)
        .background(.white, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}
