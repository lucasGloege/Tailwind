import FlightKit
import SwiftUI

/// Big brand-colored tiles to pick favorite airlines, with search.
struct AirlinePickerGrid: View {
    @Environment(UserPrefs.self) private var prefs
    @State private var text = ""

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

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
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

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
        Text(title).font(.title3.bold()).padding(.top, 4)
    }

    private func grid(_ codes: [String]) -> some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(codes, id: \.self) { code in
                AirlineTile(code: code, selected: prefs.settings.favoriteAirlines.contains(code)) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { prefs.toggleAirline(code) }
                }
            }
        }
    }
}

struct AirlineTile: View {
    let code: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    AirlineLogo(code: code, size: 30)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AirlineBrand.textColor(for: code))
                        .contentTransition(.symbolEffect(.replace))
                }
                Spacer(minLength: 16)
                Text(AirlineBrand.name(for: code))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AirlineBrand.textColor(for: code))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .background(AirlineBrand.color(for: code), in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.9 : 0), lineWidth: 3)
            }
            .opacity(selected ? 1 : 0.82)
            .scaleEffect(selected ? 1 : 0.97)
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: selected)
    }
}
