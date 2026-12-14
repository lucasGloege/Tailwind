import FlightKit
import SwiftUI

/// Livery tiles to pick favorite airlines, in order, with search.
struct AirlinePickerGrid: View {
    @Environment(UserPrefs.self) private var prefs
    @State private var text = ""

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    private var popularCodes: [String] { AirlineBrand.popular.map(\.code) }

    private var searchResults: [Airline] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return Directory.airlines.filter {
            Directory.isPassengerAirline($0)
                && ($0.code.caseInsensitiveCompare(q) == .orderedSame || $0.name.localizedCaseInsensitiveContains(q))
        }
        .sorted { a, b in
            // Exact code match first, then popular, then A–Z.
            let ae = a.code.caseInsensitiveCompare(q) == .orderedSame, be = b.code.caseInsensitiveCompare(q) == .orderedSame
            if ae != be { return ae }
            let ap = popularCodes.contains(a.code), bp = popularCodes.contains(b.code)
            if ap != bp { return ap }
            return a.name < b.name
        }
    }

    private var allAlphabetical: [Airline] {
        Directory.airlines
            .filter { !popularCodes.contains($0.code) && Directory.isPassengerAirline($0) }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search airlines", text: $text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !text.isEmpty {
                    Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if text.isEmpty {
                        sectionHeader("Popular")
                        grid(popularCodes)
                        sectionHeader("All airlines")
                        grid(allAlphabetical.map(\.code))
                    } else if searchResults.isEmpty {
                        ContentUnavailableView.search(text: text).padding(.top, 40)
                    } else {
                        grid(searchResults.map(\.code))
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.title3.weight(.semibold)).padding(.top, 4)
    }

    private func grid(_ codes: [String]) -> some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(codes, id: \.self) { code in
                AirlineTile(code: code, rank: prefs.settings.favoriteAirlines.firstIndex(of: code).map { $0 + 1 }) {
                    withAnimation(Theme.snappy) { prefs.toggleAirline(code) }
                }
            }
        }
    }
}

struct AirlineTile: View {
    let code: String
    /// Position in your preference order, or nil when not picked.
    let rank: Int?
    let action: () -> Void

    private var selected: Bool { rank != nil }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                LiveryView(code: code, logoSize: 22)
                    .frame(height: 64)
                    .overlay(alignment: .topLeading) {
                        Text(rank.map(String.init) ?? "")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.background)
                            .frame(width: 22, height: 22)
                            .background(Theme.accent, in: Circle())
                            .scaleEffect(selected ? 1 : 0.01)
                            .opacity(selected ? 1 : 0)
                            .padding(6)
                            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: rank)
                    }
                Text(AirlineBrand.name(for: code))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0x141418))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 2 : 1)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityLabel(AirlineBrand.name(for: code))
        .accessibilityValue(rank.map { "Choice \($0)" } ?? "Not picked")
    }
}
