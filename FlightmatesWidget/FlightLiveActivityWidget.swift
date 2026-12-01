import ActivityKit
import SwiftUI
import WidgetKit

/// My flight on the Lock Screen and in the Dynamic Island: a countdown before departure,
/// then "lands in" with the route filling up, then the landed card.
struct FlightLiveActivityWidget: Widget {
    init() { _ = WidgetFonts.register }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            LockScreenView(a: context.attributes, s: context.state)
                .activityBackgroundTint(WidgetPalette.hero)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let a = context.attributes, s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        AirlineBadge(code: a.airline, size: 28)
                        Text(a.flightNumber).font(.outfit(15, .semibold)).lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TrailingTime(a: a, s: s).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        RouteRow(a: a, s: s, codeSize: 32)
                        HStack {
                            BottomLeft(s: s)
                            Spacer()
                            if let delay = s.delayText {
                                Text(delay)
                                    .font(.outfit(13, .semibold))
                                    .foregroundStyle(s.isLate ? WidgetPalette.accent : WidgetPalette.muted)
                            }
                        }
                        .font(.outfit(13))
                        .foregroundStyle(WidgetPalette.muted)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 5) {
                    PlaneIcon(size: 15)
                    Text(s.phase == .countdown ? a.originCode : a.destCode)
                        .font(.outfit(13, .semibold))
                        .tracking(0.8)
                }
            } compactTrailing: {
                CompactTime(s: s)
            } minimal: {
                PlaneIcon(size: 15)
            }
            .keylineTint(WidgetPalette.accent)
        }
    }
}

// MARK: - Lock Screen

private struct LockScreenView: View {
    let a: FlightActivityAttributes
    let s: FlightActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                AirlineBadge(code: a.airline)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.outfit(14, .semibold)).lineLimit(1)
                    Text(subtitle).font(.outfit(12)).foregroundStyle(WidgetPalette.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                if s.phase != .countdown {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(s.phase == .landed ? "Landed" : "Lands in")
                            .font(.outfit(11, .semibold)).tracking(1.5).textCase(.uppercase)
                            .foregroundStyle(WidgetPalette.muted)
                        if s.phase == .landed {
                            Text(activityClock(s.landing ?? s.arrival, tz: a.destTZ)).font(.barlow(26))
                        } else {
                            CountdownText(to: s.arrival).font(.barlow(26)).multilineTextAlignment(.trailing)
                        }
                    }
                }
            }

            if s.phase == .countdown {
                CountdownRow(a: a, s: s)
            } else {
                RouteRow(a: a, s: s, codeSize: 28)
            }

            HStack {
                footerLeft
                Spacer()
                if let place = footerMiddle { Text(place) }
                Spacer()
                footerRight
            }
            .font(.outfit(12))
            .foregroundStyle(WidgetPalette.muted)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background {
            RadialGradient(colors: [WidgetPalette.mauve, WidgetPalette.mauve.opacity(0)],
                           center: UnitPoint(x: 0.88, y: -0.1), startRadius: 0, endRadius: 220)
        }
    }

    private var title: String {
        s.phase == .countdown ? "Your next flight" : "\(a.flightNumber) to \(a.destCity)"
    }

    private var subtitle: String {
        let stage: String = switch s.phase {
        case .countdown: "\(a.flightNumber) · \(a.originCity)" + (s.depTerminal.map { " T\($0)" } ?? "")
        case .taxi: "Taxiing"
        case .cruise: "Cruising"
        case .approach: "On approach"
        case .landed: "Landed in \(a.destCity)"
        }
        guard s.phase != .countdown, s.phase != .landed, let delay = s.delayText else { return stage }
        return "\(stage) · \(delay)"
    }

    @ViewBuilder private var footerLeft: some View {
        switch s.phase {
        case .countdown:
            Text(activityDay(s.departure, tz: a.originTZ))
        default:
            let time = Text(activityClock(s.takeoff ?? s.departure, tz: a.originTZ)).font(.barlow(16)).foregroundStyle(.white)
            Text("\(s.takeoff == nil ? "Departs" : "Left") \(time) \(a.originZone)")
        }
    }

    @ViewBuilder private var footerRight: some View {
        switch s.phase {
        case .countdown:
            if let delay = s.delayText { Text(delay).foregroundStyle(s.isLate ? WidgetPalette.accent : WidgetPalette.muted) }
        default:
            let time = Text(activityClock(s.landing ?? s.arrival, tz: a.destTZ)).font(.barlow(16)).foregroundStyle(.white)
            Text("\(s.phase == .landed ? "Landed" : "Lands") \(time) \(a.destZone)")
        }
    }

    /// Terminal and gate at the end that matters now: departure before takeoff, arrival after.
    private var footerMiddle: String? {
        let beforeTakeoff = s.phase == .countdown || s.phase == .taxi
        if s.phase == .landed, let belt = s.baggageBelt { return "Belt \(belt)" }
        let terminal = beforeTakeoff ? s.depTerminal : s.arrTerminal
        let gate = beforeTakeoff ? s.depGate : s.arrGate
        let parts = [terminal.map { "T\($0)" }, gate.map { "Gate \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// MNL ——✈—— NRT, with the flown part filling in.
private struct RouteRow: View {
    let a: FlightActivityAttributes
    let s: FlightActivityAttributes.ContentState
    let codeSize: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Text(a.originCode).font(.barlow(codeSize))
            RouteProgress(start: s.flightStart, end: s.arrival, done: s.phase == .landed)
            PlaneIcon(size: codeSize * 0.6, angle: 90, color: .white)
            Text(a.destCode).font(.barlow(codeSize))
        }
    }
}

/// Before departure: MNL 08:40 PHT · countdown tile · SIN 12:20 SGT.
private struct CountdownRow: View {
    let a: FlightActivityAttributes
    let s: FlightActivityAttributes.ContentState

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.originCode).font(.barlow(28))
                Text("\(activityClock(s.departure, tz: a.originTZ)) \(a.originZone)")
                    .font(.outfit(12)).foregroundStyle(WidgetPalette.muted)
            }
            Spacer()
            VStack(spacing: 4) {
                Text("Departs in").font(.outfit(10, .semibold)).tracking(1.5).textCase(.uppercase)
                    .foregroundStyle(WidgetPalette.muted)
                CountdownText(to: s.departure)
                    .font(.barlow(30))
                    .multilineTextAlignment(.center)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(a.destCode).font(.barlow(28))
                Text("\(activityClock(s.arrival, tz: a.destTZ)) \(a.destZone)")
                    .font(.outfit(12)).foregroundStyle(WidgetPalette.muted)
            }
        }
    }
}

// MARK: - Dynamic Island pieces

/// "Lands 13:42 JST", "Departs 08:40 PHT", "Landed 13:40 JST".
private struct TrailingTime: View {
    let a: FlightActivityAttributes
    let s: FlightActivityAttributes.ContentState

    var body: some View {
        let countdown = s.phase == .countdown
        let word = countdown ? "Departs" : (s.phase == .landed ? "Landed" : "Lands")
        let date = countdown ? s.departure : (s.landing ?? s.arrival)
        let time = Text(activityClock(date, tz: countdown ? a.originTZ : a.destTZ)).font(.barlow(18)).foregroundStyle(.white)
        Text("\(word) \(time) \(countdown ? a.originZone : a.destZone)")
            .font(.outfit(13))
            .foregroundStyle(WidgetPalette.muted)
            .lineLimit(1)
    }
}

/// "1:28:03 left" / "Departs in 3:12:40" / "At the gate soon".
private struct BottomLeft: View {
    let s: FlightActivityAttributes.ContentState

    var body: some View {
        switch s.phase {
        case .countdown:
            HStack(spacing: 4) {
                Text("Departs in")
                CountdownText(to: s.departure).font(.barlow(17)).foregroundStyle(.white)
            }
        case .landed:
            Text(s.baggageBelt.map { "Bags on belt \($0)" } ?? s.arrGate.map { "Gate \($0)" } ?? "Landed")
        default:
            HStack(spacing: 4) {
                CountdownText(to: s.arrival).font(.barlow(17)).foregroundStyle(.white)
                Text("left")
            }
        }
    }
}

/// Compact trailing: the yellow countdown (or a tick once landed).
private struct CompactTime: View {
    let s: FlightActivityAttributes.ContentState

    var body: some View {
        Group {
            if s.phase == .landed {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
            } else {
                CountdownText(to: s.phase == .countdown ? s.departure : s.arrival)
                    .font(.barlow(17))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 58)
            }
        }
        .foregroundStyle(WidgetPalette.accent)
    }
}

// MARK: - Previews

#Preview("Lock screen", as: .content, using: FlightActivityAttributes.preview) {
    FlightLiveActivityWidget()
} contentStates: {
    FlightActivityAttributes.ContentState.countdown
    FlightActivityAttributes.ContentState.cruise
    FlightActivityAttributes.ContentState.landed
}

#Preview("Island", as: .dynamicIsland(.expanded), using: FlightActivityAttributes.preview) {
    FlightLiveActivityWidget()
} contentStates: {
    FlightActivityAttributes.ContentState.cruise
}

extension FlightActivityAttributes {
    static let preview = FlightActivityAttributes(
        flightID: UUID(), flightNumber: "5J 5054", airline: "5J",
        originCode: "MNL", originCity: "Manila", originTZ: "Asia/Manila", originZone: "PHT",
        destCode: "NRT", destCity: "Tokyo", destTZ: "Asia/Tokyo", destZone: "JST"
    )
}

extension FlightActivityAttributes.ContentState {
    static let countdown = Self(phase: .countdown, departure: .now.addingTimeInterval(3 * 3600),
                                arrival: .now.addingTimeInterval(7 * 3600), depTerminal: "3", depGate: "112")
    static let cruise = Self(phase: .cruise, departure: .now.addingTimeInterval(-2.7 * 3600),
                             arrival: .now.addingTimeInterval(1.5 * 3600),
                             takeoff: .now.addingTimeInterval(-2.5 * 3600), delayMinutes: 12,
                             arrTerminal: "2", arrGate: "63")
    static let landed = Self(phase: .landed, departure: .now.addingTimeInterval(-4.5 * 3600),
                             arrival: .now.addingTimeInterval(-600),
                             takeoff: .now.addingTimeInterval(-4.3 * 3600),
                             landing: .now.addingTimeInterval(-600), baggageBelt: "4")
}
