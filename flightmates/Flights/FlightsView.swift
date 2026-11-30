import SwiftUI

/// Home screen, after the "Flights" artboard: full-bleed dark hero for the live flight
/// (square corners, header buttons overlaid), then friends in the air, upcoming and past.
struct FlightsView: View {
    @Environment(FlightStore.self) private var store
    @Environment(Session.self) private var session
    @State private var addingFlight = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: 28) {
                    if !store.friends.isEmpty {
                        section("Friends in the air") {
                            ForEach(store.friends) { FriendRow(friend: $0) }
                        }
                    }
                    section("Upcoming") {
                        if store.upcoming.isEmpty {
                            Text("No upcoming flights yet.").font(.outfit(15)).foregroundStyle(Palette.muted)
                        }
                        ForEach(store.upcoming) { FlightRow(tracked: $0) }
                    }
                    if !store.past.isEmpty {
                        section("Past") {
                            ForEach(store.past.prefix(10)) { FlightRow(tracked: $0) }
                        }
                    }
                    if let message = store.errorMessage {
                        Text(message).font(.outfit(13)).foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .padding(.bottom, 110)
            }
        }
        .background(Palette.bg)
        .ignoresSafeArea(.container, edges: .top)
        .refreshable { await store.refresh() }
        .task {
            // Refresh now, then every minute while the screen is up, so stages and times move
            // without a pull to refresh (the server syncs live flights every few minutes).
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .overlay(alignment: .bottom) {
            Button("Track flight") { addingFlight = true }
                .buttonStyle(PillButtonStyle())
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .sheet(isPresented: $addingFlight) { AddFlightView() }
    }

    // MARK: Hero

    private var hero: some View {
        ZStack(alignment: .topLeading) {
            Palette.hero
            RadialGradient(colors: [Palette.mauve, .clear], center: UnitPoint(x: 0.9, y: 0), startRadius: 0, endRadius: 360)

            VStack(alignment: .leading, spacing: 18) {
                header
                if let live = store.liveFlight {
                    LiveHeroCard(tracked: live)
                } else if let next = store.upcoming.first {
                    NextHeroCard(tracked: next)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No flights yet").font(.barlow(30)).textCase(.uppercase)
                        Text("Track your next flight and it shows up here.").font(.outfit(15)).foregroundStyle(Color(hex: 0xCFC4D1))
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.top, 62)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        HStack {
            Text("Flights").font(.barlow(34)).textCase(.uppercase)
            Spacer()
            Menu {
                Button("Sign out", role: .destructive) { Task { await session.signOut() } }
            } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
            }
            .liquidGlass(in: Circle())
            .accessibilityLabel("Settings")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).sectionLabel()
            content()
        }
    }
}

// MARK: - Hero cards

private struct LiveHeroCard: View {
    let tracked: TrackedFlight
    var flight: Flight { tracked.flight }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(flight.stage.label).font(.barlow(13, bold: false)).textCase(.uppercase).tracking(1.4)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Palette.accent, in: Capsule()).foregroundStyle(Color(hex: 0x0C090C))
                Spacer()
                Text(flight.flightNumber).font(.barlow(17))
            }
            RouteRow(flight: flight, inverted: true)
        }
    }
}

private struct NextHeroCard: View {
    let tracked: TrackedFlight
    var flight: Flight { tracked.flight }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Next flight").font(.barlow(13, bold: false)).textCase(.uppercase).tracking(1.4)
                    .foregroundStyle(Color(hex: 0xCFC4D1))
                Spacer()
                if let dep = flight.departure {
                    Text(dep, style: .relative).font(.barlow(17))
                }
            }
            RouteRow(flight: flight, inverted: true)
        }
    }
}

/// MNL 08:40 → NRT 13:55, each time in its airport's zone.
struct RouteRow: View {
    let flight: Flight
    var inverted = false

    var body: some View {
        HStack(alignment: .top) {
            end(flight.origin, time: flight.departure, terminal: flight.depTerminal, align: .leading)
            Spacer()
            Image(systemName: "airplane").font(.system(size: 18, weight: .semibold)).padding(.top, 12)
            Spacer()
            end(flight.dest, time: flight.arrival, terminal: flight.arrTerminal, align: .trailing)
        }
    }

    private func end(_ airport: Airport, time: Date?, terminal: String?, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 6) {
            SplitFlap(text: airport.iata, size: .large, inverted: inverted)
            SplitFlap(text: time?.clock(in: airport.timeZone) ?? "--:--", size: .small, inverted: inverted)
            Text([airport.city, terminal.map { "T\($0)" }].compactMap { $0 }.joined(separator: " · "))
                .font(.outfit(12)).opacity(0.75).lineLimit(1)
        }
    }
}

// MARK: - Rows

private struct FlightRow: View {
    let tracked: TrackedFlight
    var flight: Flight { tracked.flight }

    var body: some View {
        HStack(spacing: 12) {
            AirlineTile(code: flight.airlineIata)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(flight.origin.iata) → \(flight.dest.iata)").font(.barlow(20))
                Text(subtitle).font(.outfit(13)).foregroundStyle(Palette.muted)
            }
            Spacer()
            if let delay = flight.delayMinutes, delay >= 5, flight.stage == .scheduled {
                Text("+\(delay)m").font(.barlow(15)).foregroundStyle(.orange)
            }
        }
        .foregroundStyle(Palette.ink)
        .card()
    }

    private var subtitle: String {
        let date = flight.departure.map { d -> String in
            var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
            style.timeZone = flight.origin.timeZone
            return d.formatted(style)
        }
        return [flight.flightNumber, date].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct FriendRow: View {
    let friend: FriendFlight

    var body: some View {
        HStack(spacing: 12) {
            Text(String(friend.name.prefix(1)).uppercased())
                .font(.barlow(18)).frame(width: 34, height: 34)
                .background(Palette.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.name).font(.outfit(15, .semibold))
                Text("\(friend.flightNumber) · \(friend.originIata) → \(friend.destIata) · \(friend.stage.label)")
                    .font(.outfit(13)).foregroundStyle(Palette.muted)
            }
            Spacer()
        }
        .foregroundStyle(Palette.ink)
        .card()
    }
}

/// Brand-colored 34pt tile with the airline code.
struct AirlineTile: View {
    let code: String

    private static let colors: [String: UInt32] = [
        "PR": 0x003876, "2P": 0x003876, "5J": 0xFFC72C, "DG": 0xFFC72C, "Z2": 0xFF0000, "AK": 0xFF0000,
        "TR": 0xFFD200, "SQ": 0x1D3C78, "JL": 0xCC0000, "NH": 0x13448F, "CX": 0x006564,
    ]

    var body: some View {
        let hex = Self.colors[code] ?? 0x79697B
        let light = [0xFFC72C, 0xFFD200].contains(hex)
        Text(code).font(.barlow(15))
            .frame(width: 34, height: 34)
            .foregroundStyle(light ? Color(hex: 0x0C090C) : .white)
            .background(Color(hex: hex), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
