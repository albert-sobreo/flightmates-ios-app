import SwiftUI

/// Home screen, after the "Flights" artboard: full-bleed dark hero for the live (or next) flight,
/// then friends in the air, upcoming and past in grouped cards, and a floating glass
/// "Track flight" pill over a fade at the bottom.
struct FlightsView: View {
    @Environment(FlightStore.self) private var store
    @Environment(Session.self) private var session
    @State private var addingFlight = false
    @State private var opened: OpenedFlight?
    @State private var removing: TrackedFlight?
    @State private var showingSettings = false

    private struct OpenedFlight: Identifiable, Hashable { let id: UUID }

    var body: some View {
        // A navigation stack (with its bar hidden) so a flight pushes in and swipes back
        // from the left edge.
        NavigationStack {
            home
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: $opened) { LiveFlightView(trackedID: $0.id) }
                .navigationDestination(isPresented: $showingSettings) { SettingsView() }
        }
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                VStack(alignment: .leading, spacing: 18) {
                    if !store.friends.isEmpty {
                        section("Friends in the air", note: count(store.friends.count)) {
                            ForEach(store.friends) { FriendRow(friend: $0) }
                        }
                    }
                    let upcoming = store.upcoming.filter { $0.id != heroFlight?.id }
                    if upcoming.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Upcoming", note: "Times are local")
                            Text("No upcoming flights yet.")
                                .font(.outfit(15)).foregroundStyle(Palette.muted)
                                .padding(.horizontal, 4)
                        }
                    } else {
                        section("Upcoming", note: "Times are local") {
                            ForEach(upcoming) { t in
                                Button { opened = OpenedFlight(id: t.id) } label: { FlightRow(tracked: t) }
                                    .buttonStyle(.plain)
                                    .contextMenu { removeMenuItem(t) }
                            }
                        }
                    }
                    if !store.past.isEmpty {
                        section("Past", note: count(store.past.count)) {
                            ForEach(store.past.prefix(10)) { t in
                                Button { opened = OpenedFlight(id: t.id) } label: { FlightRow(tracked: t, past: true) }
                                    .buttonStyle(.plain)
                                    .contextMenu { removeMenuItem(t) }
                            }
                        }
                    }
                    if let message = store.errorMessage {
                        Text(message).font(.outfit(13)).foregroundStyle(.red).padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 130)
            }
        }
        .background(Palette.bg)
        .ignoresSafeArea(.container, edges: .top)
        .refreshable { await store.refresh() }
        // Rows slide in and out as flights are added, removed or change section.
        .animation(.snappy, value: store.mine.map(\.id))
        .animation(.snappy, value: store.mine.map(\.flight.stage))
        .task {
            // Refresh now, then every minute while the screen is up, so stages and times move
            // without a pull to refresh (the server syncs live flights every few minutes).
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .overlay(alignment: .bottom) { trackButton }
        .sheet(isPresented: $addingFlight) { AddFlightView() }
        .confirmationDialog(
            removing.map { "Remove \($0.flight.displayNumber) \($0.flight.origin.iata) → \($0.flight.dest.iata)?" } ?? "",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { t in
            Button("Remove flight", role: .destructive) { Task { await store.remove(t.id) } }
        } message: { _ in
            Text("It leaves your flights and friends stop seeing it. You can add it again later.")
        }
    }

    private var heroFlight: TrackedFlight? { store.liveFlight ?? store.upcoming.first }

    private func removeMenuItem(_ t: TrackedFlight) -> some View {
        Button("Remove flight", systemImage: "trash", role: .destructive) { removing = t }
    }

    private func count(_ n: Int) -> String { n == 1 ? "1 flight" : "\(n) flights" }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 22) {
            header
            if let live = store.liveFlight {
                Button { opened = OpenedFlight(id: live.id) } label: { HeroFlight(tracked: live, live: true) }
                    .buttonStyle(.plain)
                    .contextMenu { removeMenuItem(live) }
            } else if let next = store.upcoming.first {
                Button { opened = OpenedFlight(id: next.id) } label: { HeroFlight(tracked: next, live: false) }
                    .buttonStyle(.plain)
                    .contextMenu { removeMenuItem(next) }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No flights yet").font(.barlow(30)).textCase(.uppercase)
                    Text("Track your next flight and it shows up here.")
                        .font(.outfit(15)).foregroundStyle(Palette.heroMuted)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 60)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroBackground())
    }

    private var header: some View {
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Flights").font(.barlow(32)).textCase(.uppercase)
                let active = (store.liveFlight == nil ? 0 : 1) + store.upcoming.count
                if active > 0 {
                    Text("\(active)").font(.barlow(22, bold: false)).foregroundStyle(Color(hex: 0xA89BAA))
                }
            }
            Spacer()
            Button { showingSettings = true } label: {
                Image(systemName: "gearshape").font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
            }
            .tint(.white)
            .glassEffect(.regular.tint(Color.white.opacity(0.14)), in: Circle())
            .accessibilityLabel("Settings")
        }
    }

    // MARK: Lists

    private func section<Content: View>(_ title: String, note: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, note: note)
            GroupedCard { content() }
        }
    }

    private var trackButton: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(stops: [.init(color: Palette.bg.opacity(0), location: 0), .init(color: Palette.bg, location: 0.7)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 130)
                .allowsHitTesting(false)
            Button { addingFlight = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                    Text("Track flight").font(.outfit(13, .semibold)).tracking(2).textCase(.uppercase)
                }
                .foregroundStyle(.white)
                .padding(.leading, 22).padding(.trailing, 26)
                .frame(height: 60)
                .glassEffect(.regular.tint(Color(hex: 0x0C090C, opacity: 0.72)).interactive(), in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 8)
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

// MARK: - Hero flight

/// Live or next flight on the dark hero: airline tile and status, big codes with the flown arc,
/// local times at both ends, and progress.
private struct HeroFlight: View {
    let tracked: TrackedFlight
    let live: Bool
    var flight: Flight { tracked.flight }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    AirlineTile(code: flight.airlineIata)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("You · \(flight.displayNumber)").font(.outfit(15, .semibold))
                        Text(status(now)).font(.outfit(12)).foregroundStyle(Palette.heroMuted)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle().fill(Palette.accent).frame(width: 7, height: 7)
                        Text(live ? flight.stage.label : "Next")
                    }
                    .font(.outfit(11, .semibold)).tracking(1.5).textCase(.uppercase)
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(Color.white.opacity(0.12), in: Capsule())
                }

                HStack(spacing: 12) {
                    Text(flight.origin.iata).font(.barlow(64, bold: false))
                    RouteArc(progress: live ? flight.progress(at: now) : 0).frame(height: 64)
                    Text(flight.dest.iata).font(.barlow(64, bold: false))
                }
                .lineLimit(1)

                HStack(alignment: .top) {
                    end(time: flight.departure, airport: flight.origin, terminal: flight.depTerminal, align: .leading)
                    Spacer()
                    VStack(spacing: 0) {
                        Text(middleLabel(now))
                        Text(middleValue(now)).font(.barlow(22)).foregroundStyle(.white)
                    }
                    Spacer()
                    end(time: flight.arrival, airport: flight.dest, terminal: flight.arrTerminal, align: .trailing)
                }
                .font(.outfit(13)).foregroundStyle(Palette.heroMuted)

                if live {
                    ProgressBar(value: flight.progress(at: now), track: .white.opacity(0.14), fill: Palette.accent)
                }
            }
        }
    }

    private func end(time: Date?, airport: Airport, terminal: String?, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 0) {
            Text(time?.clock(in: airport.timeZone) ?? "--:--").font(.barlow(22)).foregroundStyle(.white)
            Text("\(airport.zoneAbbreviation) · \(flight.place(airport, terminal: terminal))").lineLimit(1)
        }
    }

    private func status(_ now: Date) -> String {
        let delay = Flight.delayText(live ? flight.arrivalDelayMinutes : flight.delayMinutes)
        let what: String = switch flight.stage {
        case .scheduled: flight.departure.map { $0.dayLabel(in: flight.origin.timeZone) } ?? "Scheduled"
        case .taxiOut: "Taxiing"
        case .cruise, .approach: "In the air"
        case .landed: "Landed"
        case .cancelled: "Cancelled"
        case .diverted: "Diverted"
        }
        return [what, delay].compactMap { $0 }.joined(separator: " · ")
    }

    private func middleLabel(_ now: Date) -> String {
        switch flight.stage {
        case .landed: "Landed"
        case .scheduled: "Departs in"
        default: "Lands in"
        }
    }

    private func middleValue(_ now: Date) -> String {
        switch flight.stage {
        case .landed: (flight.actualLanding ?? flight.arrival).map { $0.clock(in: flight.dest.timeZone) } ?? "--"
        case .scheduled: flight.departure.map { durationText($0.timeIntervalSince(now)) } ?? "--"
        default: flight.arrival.map { durationText($0.timeIntervalSince(now)) } ?? "--"
        }
    }
}

/// The dotted arc between the codes, with the flown part in yellow and the plane at the tip.
/// Same curve as the design's SVG: M4 58 Q60 -14 116 58 in a 120×64 box.
struct RouteArc: View {
    let progress: Double

    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 120, sy = size.height / 64
            let p0 = CGPoint(x: 4 * sx, y: 58 * sy), c = CGPoint(x: 60 * sx, y: -14 * sy), p1 = CGPoint(x: 116 * sx, y: 58 * sy)
            var full = Path(); full.move(to: p0); full.addQuadCurve(to: p1, control: c)
            ctx.stroke(full, with: .color(.white.opacity(0.3)),
                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2, 4]))

            let t = min(max(progress, 0), 1)
            guard t > 0 else { return }
            // Split the quadratic at t (de Casteljau) for the flown part.
            let q0 = lerp(p0, c, t), tip = lerp(q0, lerp(c, p1, t), t)
            var flown = Path(); flown.move(to: p0); flown.addQuadCurve(to: tip, control: q0)
            ctx.stroke(flown, with: .color(Palette.accent.opacity(0.25)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            ctx.stroke(flown, with: .color(Palette.accent), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

            let tangent = CGPoint(x: lerp(c, p1, t).x - q0.x, y: lerp(c, p1, t).y - q0.y)
            var plane = ctx
            plane.translateBy(x: tip.x, y: tip.y)
            plane.rotate(by: .radians(atan2(tangent.y, tangent.x) + .pi / 2))
            plane.scaleBy(x: 0.75, y: 0.75)
            plane.translateBy(x: -12, y: -12)
            plane.fill(PlaneGlyph.path, with: .color(Palette.accent))
        }
        .accessibilityHidden(true)
    }

    private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

// MARK: - Rows

/// "TR 391 · MNL → SIN" / "Sat, Dec 6 · Manila T1", local departure time on the right.
private struct FlightRow: View {
    let tracked: TrackedFlight
    var past = false
    var flight: Flight { tracked.flight }

    var body: some View {
        HStack(spacing: 12) {
            AirlineTile(code: flight.airlineIata)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(flight.displayNumber) · \(flight.origin.iata) → \(flight.dest.iata)")
                    .font(.outfit(15, .semibold)).lineLimit(1)
                Text(subtitle).font(.outfit(12)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(flight.departure?.clock(in: flight.origin.timeZone) ?? "--:--").font(.barlow(19, bold: false))
                Text(flight.origin.zoneAbbreviation).font(.outfit(11)).foregroundStyle(Palette.muted)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 14)
        .frame(height: 60)
        .contentShape(Rectangle())
        .opacity(past ? 0.7 : 1)
    }

    private var subtitle: String {
        let day = flight.departure?.dayLabel(in: flight.origin.timeZone)
        var parts = [day, flight.place(flight.origin, terminal: flight.depTerminal)]
        if past, flight.stage != .landed { parts.append(flight.stage.label) }
        else if let d = flight.delayMinutes, d >= 5, flight.stage == .scheduled { parts.append("\(d) min late") }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

/// "Mika · PR 102" with time left, "MNL → LAX · Cruising".
private struct FriendRow: View {
    let friend: FriendFlight

    var body: some View {
        HStack(spacing: 12) {
            AirlineTile(code: String(friend.flightNumber.prefix(2)))
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(friend.name) · \(spacedFlightNumber(friend.flightNumber))").font(.outfit(15, .semibold)).lineLimit(1)
                    Spacer()
                    if let arr = friend.estArr ?? friend.schedArr, arr > .now {
                        Text(durationText(arr.timeIntervalSinceNow)).font(.barlow(19, bold: false))
                    }
                }
                Text("\(friend.originIata) → \(friend.destIata) · \(friend.stage.label)")
                    .font(.outfit(12)).foregroundStyle(Palette.muted)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// Brand-colored 34pt tile with the airline code (`.tile`).
struct AirlineTile: View {
    let code: String

    static let colors: [String: UInt32] = [
        "PR": 0x0B2D7A, "2P": 0x0B2D7A, "5J": 0xFFC72C, "DG": 0x2E9E5B, "Z2": 0xE1251B, "AK": 0xE1251B,
        "D7": 0xE1251B, "TR": 0xFFD400, "SQ": 0x1D3C78, "JL": 0xCC0000, "NH": 0x13448F, "CX": 0x006564,
        "MM": 0xE4007F, "KE": 0x00256C, "OZ": 0x5E1F4C, "BR": 0x00704A, "CI": 0x1C3F94, "VJ": 0xE21F26,
        "3K": 0xF26722, "GK": 0xF26722, "JQ": 0xF26722,
    ]

    var body: some View {
        let hex = Self.colors[code] ?? 0x79697B
        let light = [0xFFC72C, 0xFFD400].contains(hex)
        Text(code).font(.outfit(11, .bold))
            .frame(width: 34, height: 34)
            .foregroundStyle(light ? Color(hex: 0x0C090C) : .white)
            .background(Color(hex: hex), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}
