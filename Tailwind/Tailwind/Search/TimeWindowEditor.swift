import FlightKit
import SwiftUI

/// Depart / arrive hour ranges for one leg.
struct TimeWindowEditor: View {
    let title: String
    @Binding var window: TimeWindow

    var body: some View {
        Form {
            Section {
                HourRangeRow(label: "Depart", after: $window.departAfter, before: $window.departBefore)
            } footer: {
                Text("When the first flight takes off, local time.")
            }
            Section {
                HourRangeRow(label: "Arrive", after: $window.arriveAfter, before: $window.arriveBefore)
            } footer: {
                Text("When the last flight lands, local time.")
            }
            if !window.isEmpty {
                Section {
                    Button("Reset to any time", role: .destructive) { window = TimeWindow() }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A labelled two-thumb hour slider bound to optional minute limits
/// (`nil` = no limit at that end).
private struct HourRangeRow: View {
    let label: String
    @Binding var after: Int?
    @Binding var before: Int?

    private var lower: Binding<Int> {
        Binding(get: { (after ?? 0) / 60 }, set: { after = $0 == 0 ? nil : $0 * 60 })
    }
    private var upper: Binding<Int> {
        Binding(get: { before.map { $0 / 60 } ?? 24 }, set: { before = $0 == 24 ? nil : $0 * 60 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(label).font(.headline)
                Spacer()
                Text(TimeWindowText.range(lower.wrappedValue, upper.wrappedValue))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            HourRangeSlider(lower: lower, upper: upper)
        }
        .padding(.vertical, 6)
    }
}

/// Two-thumb slider over 0…24 hours.
struct HourRangeSlider: View {
    @Binding var lower: Int
    @Binding var upper: Int

    private let thumb: CGFloat = 28

    var body: some View {
        GeometryReader { geo in
            let track = geo.size.width - thumb
            let x = { (hour: Int) in CGFloat(hour) / 24 * track }
            let hour = { (location: CGFloat) in Int(((location - thumb / 2) / track * 24).rounded()) }

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(height: 4)
                    .padding(.horizontal, thumb / 2)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(x(upper) - x(lower), 0), height: 4)
                    .offset(x: x(lower) + thumb / 2)
                knob
                    .offset(x: x(lower))
                    .gesture(DragGesture(coordinateSpace: .named("slider")).onChanged { v in
                        lower = min(max(hour(v.location.x), 0), upper - 1)
                    })
                knob
                    .offset(x: x(upper))
                    .gesture(DragGesture(coordinateSpace: .named("slider")).onChanged { v in
                        upper = max(min(hour(v.location.x), 24), lower + 1)
                    })
            }
            .coordinateSpace(name: "slider")
            .frame(height: thumb)
            .sensoryFeedback(.selection, trigger: lower)
            .sensoryFeedback(.selection, trigger: upper)
        }
        .frame(height: thumb)
    }

    private var knob: some View {
        Circle()
            .fill(.white)
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            .frame(width: thumb, height: thumb)
    }
}

enum TimeWindowText {
    static func hour(_ h: Int) -> String {
        switch h {
        case 0, 24: return "12 AM"
        case 12: return "12 PM"
        default: return h < 12 ? "\(h) AM" : "\(h - 12) PM"
        }
    }

    static func range(_ lower: Int, _ upper: Int) -> String {
        if lower == 0 && upper == 24 { return "Any time" }
        if lower == 0 { return "Before \(hour(upper))" }
        if upper == 24 { return "After \(hour(lower))" }
        return "\(hour(lower)) – \(hour(upper))"
    }

    /// One-line summary for the search screen.
    static func summary(_ w: TimeWindow) -> String {
        if w.isEmpty { return "Any time" }
        var parts: [String] = []
        if w.departAfter != nil || w.departBefore != nil {
            parts.append("Leave " + range((w.departAfter ?? 0) / 60, w.departBefore.map { $0 / 60 } ?? 24).lowercasedFirst)
        }
        if w.arriveAfter != nil || w.arriveBefore != nil {
            parts.append("arrive " + range((w.arriveAfter ?? 0) / 60, w.arriveBefore.map { $0 / 60 } ?? 24).lowercasedFirst)
        }
        return parts.joined(separator: ", ").capitalizedFirst
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
