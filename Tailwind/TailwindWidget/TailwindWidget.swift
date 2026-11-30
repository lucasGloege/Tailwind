import SwiftUI
import UIKit
import WidgetKit

// MARK: - Data (mirrors BoardSnapshot in the app's WidgetBridge.swift)

struct BoardSnapshot: Codable {
    struct Row: Codable, Identifiable {
        var id: String
        var origin: String
        var destination: String
        var dates: String
        var fare: String
        var status: String
        /// "down", "up", "same", "gone" or "booked".
        var trend: String
        var color: String
        var airline: String?
    }

    var rows: [Row]
    var updated: Date

    static let appGroup = "group.com.lucasgloege.tailwind"

    static func load() -> BoardSnapshot? {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup),
              let data = try? Data(contentsOf: dir.appendingPathComponent("board.json")) else { return nil }
        return try? JSONDecoder().decode(BoardSnapshot.self, from: data)
    }

    static let sample = BoardSnapshot(rows: [
        Row(id: "1", origin: "SFO", destination: "AMS", dates: "Dec 19–Jan 3", fare: "$842", status: "▼$36", trend: "down", color: "C8102E", airline: "DL"),
        Row(id: "2", origin: "SFO", destination: "MUC", dates: "Jan 8–Jan 22", fare: "$1,148", status: "▲$61", trend: "up", color: "05164D", airline: "LH"),
        Row(id: "3", origin: "SJC", destination: "SEA", dates: "Feb 6–Feb 8", fare: "$214", status: "Saved", trend: "same", color: "01426A", airline: "AS"),
    ], updated: Date())
}

// MARK: - Timeline

struct BoardEntry: TimelineEntry {
    let date: Date
    let snapshot: BoardSnapshot?
}

struct BoardProvider: TimelineProvider {
    func placeholder(in context: Context) -> BoardEntry {
        BoardEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
        completion(BoardEntry(date: Date(), snapshot: context.isPreview ? .sample : (BoardSnapshot.load() ?? .sample)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        // The app reloads the widget whenever prices change; this is a fallback.
        let entry = BoardEntry(date: Date(), snapshot: BoardSnapshot.load())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(3600))))
    }
}

// MARK: - Style

private enum W {
    static let background = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0F / 255)
    static let secondary = Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xAA / 255)
    static let tertiary = Color(red: 0x6B / 255, green: 0x6B / 255, blue: 0x74 / 255)
    static let hairline = Color.white.opacity(0.08)
    static let accent = Color(red: 1, green: 0x6B / 255, blue: 0x2C / 255)
    static let down = Color(red: 0x4C / 255, green: 0xC3 / 255, blue: 0x8A / 255)
    static let up = Color(red: 0xE5 / 255, green: 0x48 / 255, blue: 0x4D / 255)

    static func trend(_ t: String) -> Color {
        switch t {
        case "down": down
        case "up": up
        case "booked": accent
        default: secondary
        }
    }

    static func color(hex: String) -> Color {
        let v = UInt32(hex, radix: 16) ?? 0xFF6B2C
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    static func url(_ row: BoardSnapshot.Row) -> URL? { URL(string: "tailwind://trip/\(row.id)") }
}

/// The airline's logo on a white tile (saved by the app), or its color and
/// code until the logo has been downloaded.
private struct Chip: View {
    let row: BoardSnapshot.Row
    var size: CGFloat = 28

    private var logo: UIImage? {
        guard let code = row.airline, !code.isEmpty,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: BoardSnapshot.appGroup)
        else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent("logos/\(code).png").path)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        if let logo {
            Image(uiImage: logo)
                .resizable()
                .scaledToFit()
                .padding(size * 0.12)
                .frame(width: size, height: size)
                .background(.white, in: shape)
        } else {
            shape
                .fill(W.color(hex: row.color))
                .overlay {
                    Text(row.airline ?? "")
                        .font(.system(size: size * 0.36, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: size, height: size)
        }
    }
}

private struct TripRow: View {
    let row: BoardSnapshot.Row

    var body: some View {
        HStack(spacing: 10) {
            Chip(row: row)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(row.origin) → \(row.destination)")
                    .font(.system(size: 14, weight: .semibold))
                Text(row.dates)
                    .font(.system(size: 11))
                    .foregroundStyle(W.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                Text(row.fare)
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                Text(row.status)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(W.trend(row.trend))
            }
            .lineLimit(1)
        }
    }
}

// MARK: - Views

struct BoardWidgetView: View {
    let entry: BoardEntry
    @Environment(\.widgetFamily) private var family

    private var rows: [BoardSnapshot.Row] { entry.snapshot?.rows ?? [] }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryRectangular: rectangular
            case .systemSmall: small
            default: list(limit: family == .systemLarge ? 6 : 3)
            }
        }
        .containerBackground(for: .widget) { W.background }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Tailwind").font(.system(size: 13, weight: .semibold)).foregroundStyle(W.accent)
            Text("Save a trip to watch its price here")
                .font(.system(size: 12))
                .foregroundStyle(W.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack {
            Text("Tailwind")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(W.accent)
            Spacer()
            if let updated = entry.snapshot?.updated {
                Text(updated, style: .time)
                    .font(.system(size: 10))
                    .foregroundStyle(W.tertiary)
            }
        }
    }

    @ViewBuilder
    private var small: some View {
        if let row = rows.first {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Chip(row: row, size: 24)
                    Spacer()
                    Text(row.status)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(W.trend(row.trend))
                }
                Spacer(minLength: 6)
                Text("\(row.origin) → \(row.destination)")
                    .font(.system(size: 17, weight: .semibold))
                    .minimumScaleFactor(0.8)
                Text(row.dates)
                    .font(.system(size: 11))
                    .foregroundStyle(W.secondary)
                Text(row.fare)
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .padding(.top, 4)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(W.url(row))
        } else {
            empty
        }
    }

    @ViewBuilder
    private func list(limit: Int) -> some View {
        if rows.isEmpty {
            empty
        } else {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.bottom, 6)
                ForEach(Array(rows.prefix(limit).enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Rectangle().fill(W.hairline).frame(height: 1).padding(.leading, 38)
                    }
                    Link(destination: W.url(row) ?? URL(string: "tailwind://")!) {
                        TripRow(row: row).frame(maxHeight: .infinity)
                    }
                }
                if rows.count < limit { Spacer(minLength: 0) }
            }
        }
    }

    @ViewBuilder
    private var rectangular: some View {
        if let row = rows.first {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(row.origin) → \(row.destination)").font(.headline)
                Text("\(row.fare) · \(row.status)").font(.subheadline).monospacedDigit()
                Text(row.dates).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(W.url(row))
        } else {
            Text("No saved trips")
        }
    }

    @ViewBuilder
    private var inline: some View {
        if let row = rows.first {
            Text("\(row.origin)→\(row.destination) \(row.fare) \(row.status)")
        } else {
            Text("Tailwind")
        }
    }
}

// MARK: - Widget

struct TailwindWidget: Widget {
    let kind = "TailwindBoard"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BoardProvider()) { entry in
            BoardWidgetView(entry: entry)
        }
        .configurationDisplayName("Saved trips")
        .description("Your saved trips and their latest prices.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

#Preview(as: .systemMedium) {
    TailwindWidget()
} timeline: {
    BoardEntry(date: .now, snapshot: .sample)
}
