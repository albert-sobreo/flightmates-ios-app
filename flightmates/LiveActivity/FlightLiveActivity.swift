#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import Foundation

/// Keeps one Live Activity in step with my flights: the flight that's under way, or a
/// countdown to my next flight once it's less than 8 hours away (a Live Activity can stay
/// up for about 8 hours, so starting earlier would time out before pushback).
///
/// The app updates it whenever the flight list refreshes. In between, the activity's timers
/// and progress bar run on their own from the times it was last given.
enum FlightLiveActivity {
    private typealias Activity = ActivityKit.Activity<FlightActivityAttributes>

    /// How long before departure the countdown appears.
    static let countdownWindow: TimeInterval = 8 * 3600

    static func sync(live: TrackedFlight?, upcoming: [TrackedFlight]) async {
        // Turned off in Settings: nothing to show.
        let target = AppSettings.liveActivities ? pick(live: live, upcoming: upcoming) : nil

        // End activities for any other flight (the flight changed, or was removed).
        for activity in Activity.activities where activity.attributes.flightID != target?.flight.id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard let tracked = target else { return }
        guard let state = state(for: tracked.flight) else {
            // Cancelled or diverted: take it down.
            for activity in Activity.activities { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }

        let content = ActivityContent(state: state, staleDate: nil, relevanceScore: 100)
        let atGate = tracked.flight.actualOnBlock != nil
            || (tracked.flight.actualLanding.map { Date.now.timeIntervalSince($0) > 30 * 60 } ?? false)

        if let existing = Activity.activities.first(where: { $0.attributes.flightID == tracked.flight.id }) {
            if atGate {
                // Leave the "Landed" card up for a little while, then let it go.
                await existing.end(content, dismissalPolicy: .after(.now.addingTimeInterval(20 * 60)))
            } else if existing.content.state != state {
                await existing.update(content)
            }
            return
        }

        guard !atGate, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            _ = try Activity.request(attributes: attributes(for: tracked.flight), content: content, pushType: nil)
        } catch {
            // Turned off in Settings, or too many activities: the app still works without it.
        }
    }

    /// The live flight if I have one (and want alerts for it), else the next flight once it's
    /// inside the countdown window.
    private static func pick(live: TrackedFlight?, upcoming: [TrackedFlight]) -> TrackedFlight? {
        if let live, live.notify { return live }
        return upcoming.first { t in
            guard t.notify, let dep = t.flight.departure else { return false }
            let lead = dep.timeIntervalSinceNow
            return lead < countdownWindow && lead > -3600
        }
    }

    private static func attributes(for f: Flight) -> FlightActivityAttributes {
        FlightActivityAttributes(
            flightID: f.id,
            flightNumber: f.displayNumber,
            airline: f.airlineIata,
            originCode: f.origin.iata,
            originCity: f.origin.city,
            originTZ: f.origin.tz,
            originZone: f.origin.zoneAbbreviation,
            destCode: f.dest.iata,
            destCity: f.dest.city,
            destTZ: f.dest.tz,
            destZone: f.dest.zoneAbbreviation
        )
    }

    private static func state(for f: Flight) -> FlightActivityAttributes.ContentState? {
        guard let departure = f.departure, let arrival = f.arrival else { return nil }
        let phase: FlightActivityPhase
        switch f.stage {
        case .scheduled: phase = .countdown
        case .taxiOut: phase = .taxi
        case .cruise: phase = .cruise
        case .approach: phase = .approach
        case .landed: phase = .landed
        case .cancelled, .diverted: return nil
        }
        return .init(
            phase: phase,
            departure: departure,
            arrival: f.actualLanding ?? arrival,
            takeoff: f.actualTakeoff,
            landing: f.actualLanding,
            delayMinutes: f.arrivalDelayMinutes ?? f.delayMinutes,
            depTerminal: f.depTerminal,
            depGate: f.depGate,
            arrTerminal: f.arrTerminal,
            arrGate: f.arrGate,
            baggageBelt: f.baggageBelt
        )
    }
}
#endif
