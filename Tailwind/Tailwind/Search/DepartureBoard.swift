import SwiftUI

/// A black split-flap board of your saved trips and recent searches.
struct DepartureBoard: View {
    struct Row: Identifiable {
        let id: String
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

    private let routeWidth: CGFloat = 112
    private let fareWidth: CGFloat = 64
    private let statusWidth: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Route").frame(width: routeWidth, alignment: .leading)
                Text("Dates").frame(maxWidth: .infinity, alignment: .leading)
                Text("Fare").frame(width: fareWidth, alignment: .trailing)
                Text("Status").frame(width: statusWidth, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.boardMuted)
            .padding(.horizontal, 12)
            .frame(height: 28)

            if rows.isEmpty {
                Rectangle().fill(Theme.boardInk.opacity(0.08)).frame(height: 1)
                Text("Searches and saved trips show up here")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.boardSecondary)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }

            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                Rectangle().fill(Theme.boardInk.opacity(index == 0 ? 0.08 : 0.06)).frame(height: 1)
                Button(action: row.open) { line(row, index: index) }
                    .buttonStyle(PressableStyle(scale: 0.99))
                    .contextMenu {
                        if let remove = row.remove {
                            Button("Remove", systemImage: "trash", role: .destructive, action: remove)
                        }
                    }
            }
        }
        .background(Theme.board, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .animation(Theme.spring, value: rows.map(\.id))
        .onAppear {
            if !rows.isEmpty { SoundFX.flap.play(volume: 0.45) }
        }
    }

    private func line(_ row: Row, index: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                SplitFlapText(text: row.origin, size: 13, style: .board, delay: 0.2 + Double(index) * 0.09)
                Text("→")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.boardMuted)
                SplitFlapText(text: row.destination, size: 13, style: .board, delay: 0.3 + Double(index) * 0.09)
            }
            .frame(width: routeWidth, alignment: .leading)

            Text(row.dates)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.boardSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(row.fare)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.boardInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: fareWidth, alignment: .trailing)

            Text(row.status)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(row.statusColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: statusWidth, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
