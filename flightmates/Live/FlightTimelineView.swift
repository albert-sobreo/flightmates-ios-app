import SwiftUI

/// Flight timeline, after the "Timeline" artboard: the arrival delay up top, then each step of
/// the flight on a rail (solid where it happened, dashed through a gap in live data, light
/// for what is still to come) with split-flap times. Times show in each airport's local
/// zone, or all in the phone's zone with the toggle.
struct FlightTimelineView: View {
    let flight: Flight
    let track: [FlightPosition]

    @Environment(\.dismiss) private var dismiss
    @State private var homeZone = AppSettings.timesHome

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let rows = TimelineRows.make(flight: flight, track: track, now: context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    delayCard
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                            TimelineRowView(row: row,
                                            above: i == 0 ? nil : rows[i - 1].link,
                                            below: i == rows.count - 1 ? nil : row.link,
                                            zone: homeZone ? .current : row.zone)
                            .appearIn(order: i)
                        }
                    }
                    .padding(.vertical, 6)
                    .cardBackground()
                    if rows.contains(where: { $0.link == .gap }) {
                        HStack(spacing: 10) {
                            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 14))
                            Text("Dashed means no live signal. We fill the gap from speed and heading.")
                        }
                        .font(.outfit(12))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Palette.bg.ignoresSafeArea())
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
            }
            .buttonStyle(IconButtonStyle())
            .accessibilityLabel("Back to flight")
            VStack(alignment: .leading, spacing: 0) {
                Text("Timeline").titleStyle(32)
                Text("\(flight.displayNumber) · \(flight.origin.iata) → \(flight.dest.iata)")
                    .font(.outfit(13)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            .padding(.leading, 4)
            Spacer(minLength: 8)
            zoneToggle
        }
        .padding(.top, 8)
    }

    private var zoneToggle: some View {
        HStack(spacing: 0) {
            zoneOption("LOCAL", selected: !homeZone) { homeZone = false }
            zoneOption(Airport.zoneName(.current), selected: homeZone) { homeZone = true }
        }
        .padding(3)
        .background(Palette.chip, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Time zone")
    }

    private func zoneOption(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            Text(title)
                .font(.outfit(12, .semibold)).tracking(1.2)
                .padding(.horizontal, 12).frame(height: 38)
                .foregroundStyle(selected ? Palette.ink : Palette.muted)
                .background {
                    if selected {
                        Capsule().fill(Palette.card).shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Delay card

    private var arrivalDelay: Int? {
        if let s = flight.schedArr, let a = flight.actualOnBlock ?? flight.estArr {
            return Int((a.timeIntervalSince(s) / 60).rounded())
        }
        return flight.arrivalDelayMinutes
    }

    private var departureDelay: Int? {
        guard let s = flight.schedDep, let d = flight.actualOffBlock ?? flight.estDep else { return nil }
        return Int((d.timeIntervalSince(s) / 60).rounded())
    }

    private var delayCard: some View {
        let arr = arrivalDelay ?? 0
        let late = arr >= 5
        let early = arr <= -5
        let flapText = late ? "+\(arr)" : (early ? "-\(-arr)" : "0")
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Arrival").font(.outfit(11, .semibold)).tracking(1.8).textCase(.uppercase)
                    .foregroundStyle(Palette.heroMuted)
                HStack(alignment: .bottom, spacing: 8) {
                    SplitFlap(text: flapText, size: .medium, inverted: false)
                        .environment(\.colorScheme, .light)
                    Text(late ? "min late" : (early ? "min early" : "On time"))
                        .font(.outfit(15, .semibold)).padding(.bottom, 4)
                }
                .padding(.vertical, 4)
                if let note = delayNote(arrival: arr) {
                    Text(note).font(.outfit(13)).foregroundStyle(Palette.heroMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                Circle().stroke(Color.white.opacity(0.14), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: min(Double(abs(arr)) / 60, 1))
                    .stroke(late ? Palette.accent : Palette.ok, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 52, height: 52)
            .padding(6)
            .accessibilityLabel(Flight.delayText(arr) ?? "On time")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Palette.hero)
                .overlay(RadialGradient(colors: [Palette.mauve, Palette.mauve.opacity(0)],
                                        center: UnitPoint(x: 0.88, y: -0.1), startRadius: 0, endRadius: 220))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    /// "Left the gate 15 min late, made up 3 in the air".
    private func delayNote(arrival: Int) -> String? {
        guard let dep = departureDelay else { return nil }
        let left: String
        if abs(dep) < 5 { left = "Left the gate on time" }
        else if dep > 0 { left = "Left the gate \(dep) min late" }
        else { left = "Left the gate \(-dep) min early" }
        let madeUp = dep - arrival
        if dep >= 5, madeUp >= 3 { return "\(left), made up \(madeUp) in the air" }
        if madeUp <= -5 { return "\(left), lost \(-madeUp) on the way" }
        return left
    }
}

// MARK: - Rows

/// How the rail runs from one step to the next.
enum TimelineLink: Equatable {
    /// Happened (solid ink).
    case done
    /// No live signal between these two (dashed ink).
    case gap
    /// From now into what is still to come (dashed light).
    case ahead
    /// Between two future steps (light).
    case future
}

struct TimelineRow {
    enum State { case done, gap, now, future }
    let title: String
    let detail: String
    let time: Date
    /// Scheduled time, shown struck through when the real or estimated time differs by 5+ min.
    var scheduled: Date? = nil
    let zone: TimeZone
    let state: State
    /// Rail from this row down to the next.
    var link: TimelineLink = .future
}

enum TimelineRows {
    static func make(flight f: Flight, track: [FlightPosition], now: Date) -> [TimelineRow] {
        let o = f.origin.timeZone, d = f.dest.timeZone
        let observed = track.filter { !$0.isPredicted }
        let airborne = f.stage == .cruise || f.stage == .approach
        let landed = f.stage == .landed || f.stage == .diverted
        let pastGate = f.actualOffBlock != nil || airborne || landed || f.stage == .taxiOut
        let flying = f.actualTakeoff != nil || airborne || landed
        var rows: [TimelineRow] = []

        // Pushback.
        if let t = f.actualOffBlock ?? f.departure {
            rows.append(TimelineRow(
                title: "Pushback",
                detail: [f.origin.name + (f.depTerminal.map { " Terminal \($0)" } ?? ""), f.depGate.map { "Gate \($0)" }]
                    .compactMap { $0 }.joined(separator: " · "),
                time: t, scheduled: f.schedDep, zone: o, state: pastGate ? .done : .future))
        }

        // Takeoff.
        if let t = f.actualTakeoff ?? f.departure?.addingTimeInterval(15 * 60) {
            var detail = f.actualTakeoff == nil ? "Estimated" : f.origin.city
            if let off = f.actualOffBlock, let up = f.actualTakeoff {
                detail = "\(Int(up.timeIntervalSince(off) / 60)) min taxi"
            }
            rows.append(TimelineRow(title: "Takeoff", detail: detail, time: t, zone: o, state: flying ? .done : .future))
        }

        // Reached cruise: first point near the highest altitude seen.
        if flying, let top = observed.compactMap(\.altitudeFt).max(), top > 18_000,
           let p = observed.first(where: { ($0.altitudeFt ?? 0) >= top - 1_500 }),
           !(airborne && p.id == observed.last?.id) {
            rows.append(TimelineRow(title: "Reached cruise", detail: "\(p.altitudeFt!.formatted()) ft",
                                    time: p.recordedAt, zone: o, state: .done))
        }

        // Live data gap and now.
        if airborne {
            let lastFix = observed.last
            let gap = lastFix.map { now.timeIntervalSince($0.recordedAt) > 10 * 60 } ?? true
            if gap, let p = lastFix {
                rows.append(TimelineRow(title: "Last live position", detail: "No live signal since then",
                                        time: p.recordedAt, zone: o, state: .gap))
            }
            let last = track.last
            let unit = SpeedUnit.current
            let speed = last?.groundSpeedKt.map { unit.text(fromKnots: $0) }
            let alt = last?.altitudeFt
            let detail: String
            if gap {
                detail = speed.map { "Holding course at \($0)" } ?? "Estimated from the schedule"
            } else {
                detail = [alt.map { "\($0.formatted()) ft" }, speed].compactMap { $0 }.joined(separator: " · ")
            }
            rows.append(TimelineRow(title: gap ? "Now, predicted" : "Now", detail: detail.isEmpty ? f.stage.label : detail,
                                    time: now, zone: o, state: .now))
        }

        // Descent, landing, gate.
        let landingTime = f.actualLanding ?? f.arrival?.addingTimeInterval(-8 * 60)
        if !landed, f.stage != .approach, let l = landingTime {
            let t = l.addingTimeInterval(-25 * 60)
            if t > now || !airborne {
                rows.append(TimelineRow(title: "Start descent", detail: "Estimated", time: t, zone: d, state: .future))
            }
        }
        if let t = landingTime {
            rows.append(TimelineRow(title: "Landing", detail: f.actualLanding == nil ? "Estimated, \(f.dest.name)" : f.dest.name,
                                    time: t, zone: d, state: f.actualLanding != nil || landed ? .done : .future))
        }
        if let t = f.actualOnBlock ?? f.arrival {
            rows.append(TimelineRow(
                title: "At the gate",
                detail: [f.arrTerminal.map { "Terminal \($0)" }, f.arrGate.map { "Gate \($0)" }, f.baggageBelt.map { "Belt \($0)" }]
                    .compactMap { $0 }.joined(separator: " · ").nonEmpty ?? f.dest.city,
                time: t, scheduled: f.schedArr, zone: d, state: f.actualOnBlock != nil ? .done : .future))
        }

        // Rails between rows.
        for i in rows.indices {
            let next = i + 1 < rows.count ? rows[i + 1].state : nil
            switch (rows[i].state, next) {
            case (.gap, _): rows[i].link = .gap
            case (.now, _), (.future, _): rows[i].link = rows[i].state == .now ? .ahead : .future
            case (.done, .future?): rows[i].link = .future
            default: rows[i].link = .done
            }
        }
        return rows
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Row view

private struct TimelineRowView: View {
    let row: TimelineRow
    /// Rail coming in from the row above (nil for the first row).
    let above: TimelineLink?
    /// Rail going on to the row below (nil for the last row).
    let below: TimelineLink?
    let zone: TimeZone

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            dot.frame(width: 28).padding(.top, row.state == .now ? 2 : 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(.outfit(15, .semibold))
                Text(row.detail).font(.outfit(12)).foregroundStyle(Palette.muted).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 3) {
                SplitFlap(text: row.time.clock(in: zone), muted: row.state == .future)
                HStack(spacing: 3) {
                    if let s = row.scheduled, abs(row.time.timeIntervalSince(s)) >= 5 * 60 {
                        Text(s.clock(in: zone)).strikethrough()
                    }
                    Text(Airport.zoneName(zone))
                }
                .font(.outfit(11)).foregroundStyle(Palette.muted)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.vertical, 11).padding(.leading, 10).padding(.trailing, 14)
        .background(alignment: .topLeading) {
            // Rail: top half from the row above, bottom half to the row below, through the dot.
            GeometryReader { geo in
                let x: CGFloat = 10 + 14
                let dotY: CGFloat = 11 + 10
                ZStack(alignment: .topLeading) {
                    if let above { rail(above).frame(width: 2, height: dotY).offset(x: x - 1) }
                    if let below { rail(below).frame(width: 2, height: geo.size.height - dotY).offset(x: x - 1, y: dotY) }
                }
            }
        }
        .background(row.state == .now ? Palette.accent.opacity(0.12) : Color.clear)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var dot: some View {
        switch row.state {
        case .done:
            Circle().fill(Palette.ink).frame(width: 12, height: 12)
        case .gap:
            Circle().fill(Palette.card).overlay(Circle().stroke(Palette.ink, lineWidth: 2)).frame(width: 12, height: 12)
        case .now:
            Circle().fill(Palette.accent)
                .overlay(Circle().stroke(Color.white, lineWidth: 3))
                .overlay(Circle().stroke(Palette.ink, lineWidth: 2).padding(-2))
                .frame(width: 16, height: 16)
        case .future:
            Circle().fill(Palette.card).overlay(Circle().stroke(Palette.line, lineWidth: 2)).frame(width: 12, height: 12)
        }
    }

    @ViewBuilder private func rail(_ link: TimelineLink) -> some View {
        switch link {
        case .done: Rectangle().fill(Palette.ink)
        case .gap: DashedRail(color: Palette.ink)
        case .ahead: DashedRail(color: Palette.line)
        case .future: Rectangle().fill(Palette.chip)
        }
    }
}

private struct DashedRail: View {
    let color: Color
    var body: some View {
        GeometryReader { geo in
            Path { p in
                p.move(to: CGPoint(x: 1, y: 0))
                p.addLine(to: CGPoint(x: 1, y: geo.size.height))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, dash: [3, 4]))
        }
    }
}
