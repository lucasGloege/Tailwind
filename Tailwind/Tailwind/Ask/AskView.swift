import FlightKit
import SwiftUI

/// Ask Tailwind: plan a trip by just saying what you want.
struct AskView: View {
    @Binding var path: [Route]
    @State private var engine = AskEngine.shared
    @State private var draft = ""
    @FocusState private var focused: Bool

    private let suggestions = [
        "4–5 days in Austin in January",
        "What do flights to Iceland look like in March?",
        "First class to Italy for me and my girlfriend in May",
        "A long weekend in Mexico City in February",
    ]

    var body: some View {
        // On iPhone Duo open, the intro and its suggestions stay on the left
        // page and the conversation runs on the right one; elsewhere the
        // intro scrolls away above the conversation.
        FoldPages {
            ScrollView {
                intro
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
        } trailing: {
            conversation(showsIntro: false)
                .overlay {
                    if engine.messages.isEmpty && !engine.isWorking { emptyConversation }
                }
                .safeAreaInset(edge: .bottom) { inputBar }
        } single: {
            conversation(showsIntro: true)
                .safeAreaInset(edge: .bottom) { inputBar }
        }
        .screenBackground()
        .onAppear { AskAI.prewarm() }
        .navigationTitle("Ask")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !engine.messages.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New", systemImage: "square.and.pencil") {
                        withAnimation(Theme.spring) { engine.reset() }
                    }
                    .disabled(engine.isWorking)
                }
            }
        }
        .onChange(of: engine.openRequest) {
            guard let option = engine.openRequest else { return }
            engine.openRequest = nil
            path.append(.summary(option.query, option.flights))
        }
    }

    // MARK: Conversation

    private func conversation(showsIntro: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if showsIntro && engine.messages.isEmpty {
                        intro
                    }
                    ForEach(engine.messages) { message in
                        bubble(message)
                            .id(message.id)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if engine.isWorking {
                        working.id("working")
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.vertical, 12)
                .readableWidth()
                .animation(Theme.spring, value: engine.messages.count)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: engine.messages.count) {
                withAnimation(Theme.spring) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: engine.isWorking) {
                withAnimation(Theme.spring) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    /// The right page before you ask anything (iPhone Duo open).
    private var emptyConversation: some View {
        VStack(spacing: 10) {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Theme.tertiary)
            Text("Trips Ask finds show up here.")
                .font(.callout)
                .foregroundStyle(Theme.secondary)
        }
        .padding(Theme.screenPadding)
        .allowsHitTesting(false)
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .padding(.top, 24)
            Text("Ask Tailwind")
                .font(.largeTitle.weight(.semibold))
            Text("Say where and roughly when. I'll search real Google Flights prices and save the one you pick.")
                .font(.callout)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let reason = AskAI.unavailableReason {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.warning)
                    Text(reason).font(.footnote)
                }
                .padding(Theme.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(suggestions, id: \.self) { s in
                        Button { submit(s) } label: {
                            HStack {
                                Text(s).font(.subheadline).multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Theme.tertiary)
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .card(radius: 12)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.top, 8)
            }

            Text("Runs on Apple Intelligence, on your iPhone.")
                .font(.caption)
                .foregroundStyle(Theme.tertiary)
        }
    }

    // MARK: Bubbles

    @ViewBuilder
    private func bubble(_ message: AskMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                attachment(message.attachment)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func attachment(_ a: AskMessage.Attachment) -> some View {
        switch a {
        case .none:
            EmptyView()
        case let .plan(chips):
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(chips, id: \.self) { chip in
                        Text(chip)
                            .font(.caption.weight(.medium))
                            .pill(height: 26, padding: 10)
                            .background(Theme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        case let .options(options):
            VStack(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    TripOptionCard(number: index + 1, option: option,
                                   isSaved: LibraryStore.shared.isSaved(option.flights)) {
                        engine.save(option)
                    } open: {
                        path.append(.summary(option.query, option.flights))
                    }
                    .zoomSource(id: option.flights.last?.id ?? option.id.uuidString)
                }
            }
        case let .ballpark(picture, destination):
            BallparkCard(picture: picture, destination: destination)
        case let .saved(option):
            if let out = option.outbound {
                HStack(spacing: 10) {
                    LiveryChip(codes: [out.primaryAirlineCode ?? out.legs.first?.airlineCode ?? ""], size: 28)
                    Text("\(out.origin ?? "") → \(out.destination ?? "")").font(.subheadline.weight(.medium))
                    Spacer()
                    Button("See it in Trips") {
                        let key = SavedTrip.key(option.flights)
                        if let id = LibraryStore.shared.trips.first(where: { $0.key == key })?.id {
                            DeepLink.shared.tripID = id
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
                .padding(10)
                .card(radius: 12)
            }
        }
    }

    private var working: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p = engine.progress {
                Text(p.done < p.total ? "Searching \(p.done + 1) of \(p.total)…" : "Picking the best ones…")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .contentTransition(.numericText())
                ProgressView(value: Double(p.done), total: Double(max(1, p.total)))
                    .tint(Theme.accent)
                    .frame(maxWidth: 220)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Thinking…").font(.footnote).foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    // MARK: Input

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Where to, and when?", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { submit(draft) }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            Button { submit(draft) } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.background)
                    .frame(width: 38, height: 38)
                    .background(canSend ? Theme.accent : Theme.raised, in: Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .readableWidth()
        .background(Theme.background.opacity(0.94))
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespaces).isEmpty && !engine.isWorking && AskAI.isAvailable
    }

    private func submit(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !engine.isWorking else { return }
        draft = ""
        Task { await engine.send(t) }
    }
}

// MARK: - Cards

/// One trip Ask found: real flights, tap to open, Save to watch it.
private struct TripOptionCard: View {
    let number: Int
    let option: TripOption
    let isSaved: Bool
    let save: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 10) {
                    if let out = option.outbound { leg(out, label: option.returnFlight == nil ? "Flight" : "Out") }
                    if let back = option.returnFlight { leg(back, label: "Back") }
                }
                .padding(Theme.cardPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.99))

            Rectangle().fill(Theme.hairline).frame(height: 1)

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Format.price(option.total, currency: option.currency))
                        .font(.headline)
                        .monospacedDigit()
                    if let each = Format.perPerson(option.total, travelers: option.query.passengers.total, currency: option.currency) {
                        Text(each).font(.caption2).foregroundStyle(Theme.secondary)
                    } else {
                        Text(option.returnFlight == nil ? "One way" : "Round trip").font(.caption2).foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                Button(action: save) {
                    HStack(spacing: 6) {
                        Image(systemName: isSaved ? "star.fill" : "star")
                            .frame(width: 18, height: 18)
                            .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
                            .symbolEffect(.bounce, value: isSaved)
                        Text(isSaved ? "Saved" : "Save")
                    }
                        .font(.subheadline.weight(.semibold))
                        .pill(height: 34, padding: 14, leadingIcon: 18)
                        .background(isSaved ? Theme.raised : Theme.accent, in: Capsule())
                        .foregroundStyle(isSaved ? Theme.accent : Theme.background)
                }
                .disabled(isSaved)
                .buttonStyle(PressableStyle(scale: 0.95))
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, 10)
        }
        .card(radius: 16)
        .overlay(alignment: .topTrailing) {
            Text("\(number)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Theme.secondary)
                .padding(10)
        }
    }

    private func leg(_ flight: Flight, label: String) -> some View {
        HStack(spacing: 12) {
            LiveryChip(codes: Array(flight.airlineCodes.prefix(2)), size: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "")")
                        .font(.callout.weight(.medium))
                        .monospacedDigit()
                    if flight.arrivalDayOffset > 0 {
                        Text("+\(flight.arrivalDayOffset)").font(.caption2).foregroundStyle(Theme.secondary)
                    }
                }
                Text("\(label) \(flight.departure?.date.shortString ?? "") · \(flight.origin ?? "")→\(flight.destination ?? "") · \(Format.stopsShort(flight)) · \(Format.duration(flight.durationMinutes))")
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
    }
}

/// The price picture for a ballpark question.
private struct BallparkCard: View {
    let picture: Ballpark
    let destination: String

    private func p(_ v: Double) -> String { Format.price(v, currency: picture.currency) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(destination).font(.headline)
                Spacer()
                Text(picture.datesChecked == 1 ? "1 date checked" : "\(picture.datesChecked) dates checked").font(.caption).foregroundStyle(Theme.tertiary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(p(picture.low)).font(.system(size: 28, weight: .semibold)).monospacedDigit()
                if picture.high > picture.low {
                    Text("to \(p(picture.high))").font(.subheadline).foregroundStyle(Theme.secondary).monospacedDigit()
                }
            }
            // A range needs at least two different prices.
            if picture.high > picture.low {
                GeometryReader { geo in
                    let span = max(1, picture.high - picture.low)
                    let x = geo.size.width * (picture.median - picture.low) / span
                    ZStack(alignment: .leading) {
                        Capsule().fill(LinearGradient(colors: [Theme.priceDown, Theme.raised], startPoint: .leading, endPoint: .trailing))
                            .frame(height: 6)
                        Rectangle().fill(.white).frame(width: 2, height: 12).offset(x: x - 1)
                    }
                    .frame(height: 12)
                }
                .frame(height: 12)
                Text("Typical \(p(picture.median))").font(.caption).foregroundStyle(Theme.secondary)
            }

            VStack(spacing: 0) {
                row("Cheapest dates", picture.cheapestReturn.map { "\(picture.cheapestDeparture.shortString) – \($0.shortString)" } ?? picture.cheapestDeparture.shortString)
                if let n = picture.nonstopLow { row("Nonstop from", p(n)) }
                if let c = picture.connectingLow { row("With stops from", p(c)) }
            }
            if !picture.airlines.isEmpty {
                HStack(spacing: 8) {
                    ForEach(picture.airlines.indices, id: \.self) { i in
                        let a = picture.airlines[i]
                        HStack(spacing: 6) {
                            LiveryChip(codes: [a.code], size: 20)
                            Text(p(a.price)).font(.caption).monospacedDigit()
                        }
                    }
                }
            }
            Text("Prices right now, not a guarantee")
                .font(.caption2)
                .foregroundStyle(Theme.tertiary)
        }
        .padding(Theme.cardPadding)
        .card(radius: 16)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline).foregroundStyle(Theme.secondary).monospacedDigit()
        }
        .padding(.vertical, 6)
    }
}
