import SwiftUI

/// Your saved trips and recent searches as quiet rows, in the same style as
/// flight rows: airline chip · route and dates · price and change.
struct RecentSavedList: View {
    struct Row: Identifiable {
        let id: String
        /// Main airline for the chip; nil for a recent search.
        let airline: String?
        let origin: String
        let destination: String
        let dates: String
        let fare: String
        let status: String
        let statusColor: Color
        let open: () -> Void
        /// Recent searches can be removed; saved trips are removed from Saved.
        let remove: (() -> Void)?
    }

    let rows: [Row]

    var body: some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                Text("Your searches and saved trips show up here")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }

            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 44)
                }
                Button(action: row.open) { line(row) }
                    .buttonStyle(PressableStyle(scale: 0.99))
                    .contextMenu {
                        if let remove = row.remove {
                            Button("Remove", systemImage: "trash", role: .destructive, action: remove)
                        }
                    }
            }
        }
        .animation(Theme.spring, value: rows.map(\.id))
    }

    private func line(_ row: Row) -> some View {
        HStack(spacing: 12) {
            if let airline = row.airline {
                LiveryChip(codes: [airline], size: 32)
            } else {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 32, height: 32)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("\(row.origin) → \(row.destination)")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                Text(row.dates)
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
            }
            .lineLimit(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                if !row.fare.isEmpty {
                    Text(row.fare)
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                Text(row.status)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(row.statusColor)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
