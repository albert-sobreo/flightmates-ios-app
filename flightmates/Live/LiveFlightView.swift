import SwiftUI
import MapKit

/// One live flight screen that changes with the stage, after the "Live flight" artboard:
/// the dotted globe while cruising and an Apple map near the ground fill the screen, with
/// glass header controls, stage chips, a note, and a frosted info panel at the bottom
/// (split-flap codes and local times, three stats, and the Taxi · Cruise · Approach · Landed
/// stepper).
struct LiveFlightView: View {
    let trackedID: UUID

    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    // Read so the screen redraws when these settings change.
    @AppStorage(SettingsKey.speedUnit) private var speedUnit = SpeedUnit.kmh
    @AppStorage(SettingsKey.globeWhileCruising) private var globeWhileCruising = true
    @Environment(\.colorScheme) private var scheme
    @State private var track: [FlightPosition] = []
    @State private var camera: MapCameraPosition = .automatic
    @State private var cameraSet = false
    @State private var globe = GlobeControl()
    @State private var showingTimeline = false
    /// Open area between the header and the note/panel, in global coordinates; the map
    /// centres the plane in it rather than on the whole screen.
    @State private var mapGap: CGRect = .zero

    private var tracked: TrackedFlight? { store.mine.first { $0.id == trackedID } }

    var body: some View {
        if let flight = tracked?.flight {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                content(flight, now: context.date)
            }
            .task(id: flight.id) {
                while !Task.isCancelled {
                    // First load: the whole path. After that: only what is new since the last
                    // observed point. Predicted points are replaced by the server on every sync,
                    // so drop ours and take the fresh ones that come with the update.
                    if let since = track.last(where: { !$0.isPredicted })?.recordedAt {
                        if let new = try? await store.positions(for: flight.id, after: since) {
                            track = track.filter { !$0.isPredicted } + new
                        }
                    } else if let t = try? await store.positions(for: flight.id) {
                        track = t
                    }
                    try? await Task.sleep(for: .seconds(30))
                }
            }
        } else {
            ZStack { HeroBackground().ignoresSafeArea(); ProgressView().tint(.white) }
                .overlay(alignment: .topLeading) { backButton(onMap: false).padding(16) }
        }
    }

    // MARK: Layout

    private func content(_ flight: Flight, now: Date) -> some View {
        let live = LiveState(flight: flight, track: track, now: now)
        let onMap = !live.showsGlobe
        return ZStack(alignment: .top) {
            hero(flight, live: live)
                .ignoresSafeArea()
                // Cross-fade between globe and map when the stage changes.
                .animation(.easeInOut(duration: 0.7), value: live.showsGlobe)

            VStack(spacing: 0) {
                header(flight, onMap: onMap)
                HStack(alignment: .top) {
                    chips(live, onMap: onMap)
                    Spacer()
                    if onMap {
                        Button { recenter(live) } label: {
                            Image(systemName: "scope").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44)
                        }
                        .foregroundStyle(Palette.ink)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .accessibilityLabel("Recenter on plane")
                    }
                }
                .padding(.top, 14)
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { mapGap = $0 }
                if let note = live.note {
                    noteCard(note, predicted: live.isPredicted && live.showsGlobe)
                        .padding(.bottom, 14)
                }
            }
            .padding(.horizontal, 16)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                panel(flight, live: live)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showingTimeline) {
            FlightTimelineView(flight: flight, track: track)
                .toolbar(.hidden, for: .navigationBar)
        }
        // Globe gestures: pinch to zoom, press and drag to spin, double tap to reset. Attached
        // to the whole screen so the header and panel overlays can't swallow them.
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { globe.pinch = $0.magnification }
                .onEnded { globe.endPinch($0.magnification) },
            isEnabled: !onMap)
        .simultaneousGesture(
            DragGesture(minimumDistance: 4)
                // Leave the left edge to the swipe-back gesture.
                .onChanged { if $0.startLocation.x > 24 { globe.drag = $0.translation } }
                .onEnded { if $0.startLocation.x > 24 { globe.endDrag($0.translation) } },
            isEnabled: !onMap)
        // Double tap: reset the globe, or recentre the map on the plane.
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                if onMap { recenter(live) } else { withAnimation(.snappy) { globe.reset() } }
            })
    }

    @ViewBuilder
    private func hero(_ flight: Flight, live: LiveState) -> some View {
        if live.showsGlobe {
            ZStack {
                ZStack {
                    Palette.hero
                    RadialGradient(colors: [Palette.plum, Palette.plum.opacity(0)], center: UnitPoint(x: 0.5, y: 1.08), startRadius: 0, endRadius: 520)
                    RadialGradient(colors: [Palette.mauve, Palette.mauve.opacity(0)], center: UnitPoint(x: 0.92, y: -0.08), startRadius: 0, endRadius: 320)
                }
                DottedGlobe(origin: flight.origin.coordinate, originCode: flight.origin.iata,
                            dest: flight.dest.coordinate, destCode: flight.dest.iata,
                            track: track.map(\.coordinate), plane: live.plane,
                            control: globe)
            }
        } else {
            GeometryReader { geo in
                let frame = geo.frame(in: .global)
                GroundMap(track: track, plane: live.plane, heading: live.heading,
                          origin: flight.origin, dest: flight.dest,
                          span: live.mapSpan, camera: $camera)
                    // Centre on the visible gap, not behind the header or panel.
                    .safeAreaPadding(EdgeInsets(
                        top: mapGap == .zero ? 0 : max(0, mapGap.minY - frame.minY),
                        leading: 0,
                        bottom: mapGap == .zero ? 0 : max(0, frame.maxY - mapGap.maxY),
                        trailing: 0))
            }
            .onAppear { if !cameraSet { recenter(live); cameraSet = true } }
            .onChange(of: mapGap) { recenter(live) }
        }
    }

    private func recenter(_ live: LiveState) {
        withAnimation { camera = GroundMap.camera(on: live.plane, heading: live.heading, span: live.mapSpan) }
    }

    // MARK: Header and chips

    private func backButton(onMap: Bool) -> some View {
        Button { dismiss() } label: {
            Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
        }
        .foregroundStyle(onMap ? Palette.ink : .white)
        .glassEffect(onMap ? .regular.interactive() : .regular.tint(.white.opacity(0.14)).interactive(), in: Circle())
        .accessibilityLabel("Back to flights")
    }

    private func header(_ flight: Flight, onMap: Bool) -> some View {
        let fg: Color = onMap ? Palette.ink : .white
        return HStack(spacing: 8) {
            backButton(onMap: onMap)
            HStack(spacing: 10) {
                AirlineTile(code: flight.airlineIata)
                VStack(alignment: .leading, spacing: 0) {
                    Text(flight.displayNumber).font(.barlow(26)).textCase(.uppercase)
                    Text([Airlines.name(flight.airlineIata), flight.aircraftType].compactMap { $0 }.joined(separator: " · "))
                        .font(.outfit(12))
                        .foregroundStyle(onMap ? Palette.muted : Palette.heroMuted)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 4)
            Spacer()
            ShareLink(item: shareText(flight)) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44)
            }
            .glassEffect(onMap ? .regular.interactive() : .regular.tint(.white.opacity(0.14)).interactive(), in: Circle())
            .accessibilityLabel("Share flight")
        }
        .foregroundStyle(fg)
        .padding(.top, 8)
    }

    private func chips(_ live: LiveState, onMap: Bool) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(live.flight.stage == .landed ? Palette.ok : Palette.accent).frame(width: 7, height: 7)
                Text(live.chipA).font(.outfit(11, .semibold)).tracking(1.5).textCase(.uppercase)
            }
            .padding(.horizontal, 12).frame(height: 30)
            .glassEffect(onMap ? .regular : .regular.tint(.white.opacity(0.14)), in: Capsule())
            if let b = live.chipB {
                Text(b).font(.barlow(15, bold: false))
                    .padding(.horizontal, 12).frame(height: 30)
                    .glassEffect(onMap ? .regular : .regular.tint(.white.opacity(0.14)), in: Capsule())
            }
        }
        .foregroundStyle(onMap ? Palette.ink : .white)
    }

    private func noteCard(_ note: (String, String), predicted: Bool) -> some View {
        HStack(spacing: 10) {
            if predicted {
                Canvas { ctx, size in
                    var p = Path(); p.move(to: CGPoint(x: 1, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width - 1, y: size.height / 2))
                    ctx.stroke(p, with: .color(Palette.accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [4, 3]))
                }
                .frame(width: 26, height: 10)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(note.0).font(.outfit(13, .semibold))
                Text(note.1).font(.outfit(12)).foregroundStyle(Palette.heroMuted)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .glassEffect(.regular.tint(Color(hex: 0x1D161E, opacity: 0.42)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Panel

    private func panel(_ flight: Flight, live: LiveState) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                endColumn(flight, airport: flight.origin, terminal: flight.depTerminal, time: flight.departure,
                          footnote: schedFootnote(flight), align: .leading)
                VStack(spacing: 6) {
                    Text(live.blockTime).font(.barlow(15, bold: false)).foregroundStyle(Palette.muted)
                    knobBar(live.progress)
                }
                endColumn(flight, airport: flight.dest, terminal: flight.arrTerminal, time: flight.arrival,
                          footnote: flight.arrival.map { AttributedString("\($0.clock(in: flight.origin.timeZone)) in \(flight.origin.city)") },
                          align: .trailing)
            }
            .padding(.horizontal, 4).padding(.top, 2)

            HStack(spacing: 0) {
                stat(live.stat1.0) {
                    Text(live.stat1.1).font(.barlow(24, bold: false))
                        .contentTransition(.numericText()).animation(.snappy, value: live.stat1.1)
                }
                Rectangle().fill(Palette.bg).frame(width: 1, height: 40)
                stat(live.stat2.0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(live.stat2.1).font(.barlow(24, bold: false))
                            .contentTransition(.numericText()).animation(.snappy, value: live.stat2.1)
                        if let u = live.stat2.2 { Text(u).font(.barlow(14, bold: false)).foregroundStyle(Palette.muted) }
                    }
                }
                Rectangle().fill(Palette.bg).frame(width: 1, height: 40)
                stat("Status") {
                    Text(live.status.text).font(.outfit(13, .semibold)).lineLimit(1)
                        .padding(.horizontal, 10).frame(height: 28)
                        .foregroundStyle(live.status.tone.fg)
                        .background(live.status.tone.bg, in: Capsule())
                        .contentTransition(.interpolate)
                        .animation(.snappy, value: live.status.text)
                }
            }
            .padding(.vertical, 12)
            .background(scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.5),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            PhaseStepper(current: live.stepIndex)

            // "Flight timeline" pill, after the design's floating glass button.
            Button { showingTimeline = true } label: {
                Label("Flight timeline", systemImage: "list.bullet")
                    .font(.outfit(13, .semibold)).tracking(2).textCase(.uppercase)
                    .padding(.horizontal, 24).frame(height: 52)
                    .foregroundStyle(.white)
                    .background(Color(hex: 0x0C090C, opacity: 0.72), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 4)
        .background {
            // Glass that runs on under the home indicator.
            let shape = UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
            Color.clear
                .glassEffect(.regular.tint(scheme == .dark ? Color(hex: 0x161117, opacity: 0.55) : Color(hex: 0xF7F5F7, opacity: 0.5)), in: shape)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// "Sched 08:15" with the old time struck through, when the departure moved.
    private func schedFootnote(_ flight: Flight) -> AttributedString? {
        guard let d = flight.delayMinutes, abs(d) >= 5, let s = flight.schedDep else { return nil }
        var out = AttributedString("Sched ")
        var t = AttributedString(s.clock(in: flight.origin.timeZone))
        t.strikethroughStyle = .single
        out.append(t)
        return out
    }

    private func zone(_ airport: Airport) -> some View {
        Text(airport.zoneAbbreviation).font(.outfit(13)).foregroundStyle(Palette.muted)
    }

    private func endColumn(_ flight: Flight, airport: Airport, terminal: String?, time: Date?, footnote: AttributedString?, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 2) {
            Text("\(airport.city)\(terminal.map { " · T\($0)" } ?? "")").sectionLabel().lineLimit(1)
            SplitFlap(text: airport.iata, size: .medium).padding(.vertical, 4)
            // Time zone faces the middle: right of the time on the departure column, left of
            // it on the arrival column, so the times line up with the screen edges.
            HStack(spacing: 6) {
                if align == .trailing { zone(airport) }
                SplitFlap(text: time?.clock(in: airport.timeZone) ?? "--:--")
                if align == .leading { zone(airport) }
            }
            if let footnote {
                Text(footnote).font(.outfit(12)).foregroundStyle(Palette.muted).lineLimit(1)
            } else {
                Text(" ").font(.outfit(12))
            }
        }
        .frame(maxWidth: .infinity, alignment: align == .leading ? .leading : .trailing)
    }

    private func knobBar(_ value: Double) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Palette.chip).frame(width: 92, height: 4)
            Capsule().fill(Palette.ink).frame(width: 92 * value, height: 4)
            Circle().fill(Palette.card).frame(width: 12, height: 12)
                .overlay(Circle().stroke(Palette.ink, lineWidth: 3))
                .offset(x: 92 * value - 6)
        }
        .frame(width: 92, height: 12)
        .animation(.smooth(duration: 0.9), value: value)
        .accessibilityLabel("\(Int(value * 100)) percent of the flight flown")
    }

    private func stat<V: View>(_ key: String, @ViewBuilder value: () -> V) -> some View {
        VStack(spacing: 2) {
            Text(key).font(.barlow(11, bold: false)).textCase(.uppercase).tracking(1.3).foregroundStyle(Palette.muted)
            value().frame(height: 30)
        }
        .frame(maxWidth: .infinity)
    }

    private func shareText(_ flight: Flight) -> String {
        let arr = flight.arrival.map { " landing \($0.clock(in: flight.dest.timeZone)) \(flight.dest.zoneAbbreviation)" } ?? ""
        return "I'm on \(flight.displayNumber) \(flight.origin.iata) → \(flight.dest.iata)\(arr). Follow along on Flightmates."
    }
}

// MARK: - Phase stepper

/// Taxi · Cruise · Approach · Landed with a rail; past steps filled, the current one yellow.
private struct PhaseStepper: View {
    /// 0...3, or -1 before taxi.
    let current: Int
    private let labels = ["Taxi", "Cruise", "Approach", "Landed"]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width / 4
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Palette.chip).frame(width: w * 3, height: 2).offset(x: w / 2, y: 20)
                Rectangle().fill(Palette.ink).frame(width: w * CGFloat(max(current, 0)), height: 2).offset(x: w / 2, y: 20)
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { i in
                        VStack(spacing: 6) {
                            dot(i)
                            Text(labels[i]).font(.outfit(11, .semibold)).tracking(1.3).textCase(.uppercase)
                                .foregroundStyle(i <= current ? Palette.ink : Palette.muted)
                        }
                        .padding(.top, 14)
                        .frame(width: w)
                    }
                }
            }
        }
        .frame(height: 56)
        .animation(.spring(duration: 0.6, bounce: 0.25), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(current >= 0 ? "Phase: \(labels[current])" : "Not departed yet")
    }

    @ViewBuilder
    private func dot(_ i: Int) -> some View {
        if i == current {
            Circle().fill(Palette.accent).frame(width: 14, height: 14)
                .overlay(Circle().stroke(Palette.card, lineWidth: 3))
                .overlay(Circle().stroke(Palette.ink, lineWidth: 2).padding(-2))
        } else if i < current {
            Circle().fill(Palette.ink).frame(width: 14, height: 14)
        } else {
            Circle().fill(Palette.card).frame(width: 14, height: 14)
                .overlay(Circle().stroke(Color(hex: 0xCFC4D1), lineWidth: 2).padding(1))
        }
    }
}

// MARK: - What the screen shows for each stage

private struct LiveState {
    let flight: Flight
    let track: [FlightPosition]
    let now: Date

    var last: FlightPosition? { track.last }
    var isPredicted: Bool { last?.isPredicted ?? false }
    var minutesSinceFix: Int? {
        track.last(where: { !$0.isPredicted }).map { Int(now.timeIntervalSince($0.recordedAt) / 60) }
    }

    var showsGlobe: Bool { flight.stage == .cruise && AppSettings.globeWhileCruising }
    var nearDestination: Bool { flight.stage == .approach || flight.stage == .landed || flight.stage == .diverted }

    var progress: Double {
        switch flight.stage {
        case .landed: return 1
        case .scheduled, .taxiOut, .cancelled: return 0
        default:
            if let p = last { return GreatCircle.fraction(of: p.coordinate, from: flight.origin.coordinate, to: flight.dest.coordinate) }
            return flight.progress(at: now)
        }
    }

    var plane: CLLocationCoordinate2D {
        // Landed: sit on the arrival airport, not the last radar fix short of it.
        if flight.stage == .landed { return flight.dest.coordinate }
        if let p = last { return p.coordinate }
        switch flight.stage {
        case .scheduled, .taxiOut, .cancelled: return flight.origin.coordinate
        case .landed: return flight.dest.coordinate
        default: return GreatCircle.interpolate(from: flight.origin.coordinate, to: flight.dest.coordinate, fraction: flight.progress(at: now))
        }
    }

    var heading: Double { Double(last?.trackDeg ?? 0) }

    var mapSpan: CLLocationDistance {
        switch flight.stage {
        case .approach: 60_000
        default: 5_000
        }
    }

    var stepIndex: Int {
        switch flight.stage {
        case .scheduled, .cancelled: -1
        case .taxiOut: 0
        case .cruise: 1
        case .approach: 2
        case .landed, .diverted: 3
        }
    }

    var chipA: String {
        switch flight.stage {
        case .approach: "Final approach"
        case .scheduled: "Scheduled"
        default: flight.stage.label
        }
    }

    var chipB: String? {
        switch flight.stage {
        case .scheduled, .taxiOut: flight.depGate.map { "Gate \($0)" } ?? flight.depTerminal.map { "T\($0)" }
        case .cruise: last?.altitudeFt.flatMap { $0 > 1000 ? String(format: "FL%03d", $0 / 100) : nil }
        case .approach: flight.arrTerminal.map { "T\($0)" }
        case .landed: flight.arrGate.map { "Gate \($0)" } ?? flight.arrTerminal.map { "T\($0)" }
        default: nil
        }
    }

    var note: (String, String)? {
        let o = flight.origin, d = flight.dest
        switch flight.stage {
        case .scheduled:
            guard let dep = flight.departure else { return nil }
            return ("Departs \(dep.clock(in: o.timeZone)) \(o.zoneAbbreviation)", "\(dep.dayLabel(in: o.timeZone)) from \(flight.place(o, terminal: flight.depTerminal))")
        case .taxiOut:
            let gate = flight.depGate.map { " from Gate \($0)" } ?? ""
            let takeoff = flight.departure.map { "Takeoff expected \($0.clock(in: o.timeZone))" } ?? "Taxiing to the runway"
            return ("Taxiing\(gate)", takeoff)
        case .cruise:
            if let m = minutesSinceFix, m >= 8 {
                return ("Out of coverage · \(m) min", "Showing the predicted position")
            }
            let speed = last?.groundSpeedKt.map { SpeedUnit.current.text(fromKnots: $0) }
            let updated = minutesSinceFix.map { $0 < 1 ? "Updated just now" : "Updated \($0) min ago" }
            return ("Live position", [speed, updated].compactMap { $0 }.joined(separator: " · "))
        case .approach:
            let vs = last?.verticalSpeedFpm.map { "Descending \(abs($0)) ft/min" } ?? "Descending"
            return ("Map view below 10,000 ft", "\(vs) toward \(d.city)")
        case .landed:
            let at = flight.actualLanding ?? flight.arrival
            let here = at.map { "\($0.clock(in: d.timeZone)) here, \($0.clock(in: o.timeZone)) in \(o.city)" }
            let belt = flight.baggageBelt.map { "Bags on belt \($0)" }
            return ("Welcome to \(d.city)", [here, belt].compactMap { $0 }.joined(separator: " · "))
        case .cancelled: return ("Flight cancelled", "Check with \(Airlines.name(flight.airlineIata) ?? "the airline") for rebooking")
        case .diverted: return ("Flight diverted", "We'll update when it lands")
        }
    }

    var stat1: (String, String) {
        switch flight.stage {
        case .scheduled: ("Departs in", flight.departure.map { durationText($0.timeIntervalSince(now)) } ?? "--")
        case .taxiOut: ("Takeoff in", flight.departure.map { $0 > now ? durationText($0.timeIntervalSince(now)) : "Soon" } ?? "Soon")
        case .landed: ("Arrived", (flight.actualLanding ?? flight.arrival).map { $0.clock(in: flight.dest.timeZone) } ?? "--")
        default: ("Lands in", flight.arrival.map { durationText($0.timeIntervalSince(now)) } ?? "--")
        }
    }

    var stat2: (String, String, String?) {
        switch flight.stage {
        case .scheduled, .taxiOut: ("Gate", flight.depGate ?? "—", nil)
        case .cruise:
            ("Speed", last?.groundSpeedKt.map { SpeedUnit.current.value(fromKnots: $0).formatted() } ?? "—", SpeedUnit.current.label)
        case .approach: ("Altitude", last?.altitudeFt.map { max($0, 0).formatted() } ?? "—", "ft")
        default:
            if let belt = flight.baggageBelt { ("Bags", "Belt \(belt)", nil) } else { ("Gate", flight.arrGate ?? "—", nil) }
        }
    }

    enum Tone {
        case late, ok, neutral
        var bg: Color {
            switch self {
            case .late: Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x3A2C10) : UIColor(hex: 0xFCEFD2) })
            case .ok: Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x173323) : UIColor(hex: 0xDDF1E4) })
            case .neutral: Palette.chip
            }
        }
        var fg: Color {
            switch self {
            case .late: Palette.warnFg
            case .ok: Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x8FE0AE) : UIColor(hex: 0x1E5B34) })
            case .neutral: Palette.ink
            }
        }
    }

    var status: (text: String, tone: Tone) {
        switch flight.stage {
        case .landed: return ("Arrived", .ok)
        case .cancelled: return ("Cancelled", .late)
        case .diverted: return ("Diverted", .late)
        default:
            let m = (flight.stage == .scheduled || flight.stage == .taxiOut) ? flight.delayMinutes : flight.arrivalDelayMinutes
            guard let m else { return ("Scheduled", .neutral) }
            if m >= 5 { return ("\(m) min late", .late) }
            return (m <= -5 ? "\(-m) min early" : "On time", .ok)
        }
    }

    /// Scheduled gate-to-gate time, "4h 12m".
    var blockTime: String {
        guard let a = flight.schedDep ?? flight.departure, let b = flight.schedArr ?? flight.arrival else { return "" }
        return durationText(b.timeIntervalSince(a))
    }
}

extension Airport {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

/// Display names for the airlines the app focuses on (codes come from the server).
enum Airlines {
    static func name(_ iata: String) -> String? { names[iata] }
    private static let names: [String: String] = [
        "PR": "Philippine Airlines", "2P": "PAL Express", "5J": "Cebu Pacific", "DG": "Cebgo",
        "Z2": "AirAsia Philippines", "AK": "AirAsia", "D7": "AirAsia X", "TR": "Scoot", "SQ": "Singapore Airlines",
        "JL": "Japan Airlines", "NH": "ANA", "CX": "Cathay Pacific", "MM": "Peach", "KE": "Korean Air",
        "OZ": "Asiana", "BR": "EVA Air", "CI": "China Airlines", "VJ": "VietJet", "3K": "Jetstar Asia",
        "GK": "Jetstar Japan", "JQ": "Jetstar",
    ]
}
