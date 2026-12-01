import Foundation
import Observation
import Supabase

/// Loads the signed-in user's flights and friends' active flights, and adds flights.
@Observable
final class FlightStore {
    private(set) var mine: [TrackedFlight] = []
    private(set) var friends: [FriendFlight] = []
    private(set) var isLoading = false
    var errorMessage: String?

    private let client = Backend.client

    /// My flight that is taxiing, in the air, or just landed.
    var liveFlight: TrackedFlight? {
        mine.first { $0.flight.stage.isActive || ($0.flight.stage == .landed && isRecent($0.flight.actualLanding)) }
    }

    var upcoming: [TrackedFlight] {
        // Keep scheduled flights for 12 h past departure: a flight that already took off can
        // still read "scheduled" until the next sync moves it on, and it must not vanish.
        mine.filter { $0.flight.stage == .scheduled && ($0.flight.departure ?? .distantFuture) > .now.addingTimeInterval(-12 * 3600) }
            .sorted { ($0.flight.departure ?? .distantFuture) < ($1.flight.departure ?? .distantFuture) }
    }

    var past: [TrackedFlight] {
        mine.filter { $0.flight.stage == .landed || $0.flight.stage == .cancelled || $0.flight.stage == .diverted }
            .filter { $0.id != liveFlight?.id }
            .sorted { ($0.flight.departure ?? .distantPast) > ($1.flight.departure ?? .distantPast) }
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let m: [TrackedFlight] = client.from("tracked_flights")
                .select(TrackedFlight.select)
                .execute().value
            async let f: [FriendFlight] = client.from("friend_flights")
                .select("user_id, username, display_name, flight_id, flight_number, origin_iata, dest_iata, stage, est_arr, sched_arr")
                .execute().value
            (mine, friends) = try await (m, f)
            errorMessage = nil
            #if canImport(ActivityKit) && os(iOS)
            await FlightLiveActivity.sync(live: liveFlight, upcoming: upcoming)
            #endif
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    struct TrackRequest: Encodable {
        let flight_number: String
        let service_date: String
        var origin_iata: String?
        var dest_iata: String?
        var sched_dep: String?
        var role = "passenger"
        var seat: String?
        var booking_ref: String?
    }

    struct TrackResponse: Decodable {
        let tracked_flight_id: UUID?
        let flight_id: UUID?
        let error: String?
        let needs_manual: Bool?
    }

    /// One leg offered back when a flight number flies several times that day.
    struct Leg: Decodable, Hashable, Identifiable {
        let origin: String?
        let dest: String?
        let sched_dep: String?
        var id: String { "\(origin ?? "")-\(dest ?? "")-\(sched_dep ?? "")" }
    }

    enum TrackError: LocalizedError {
        /// Several legs that day: ask which one (resend with `origin_iata`).
        case pickLeg([Leg])
        /// FlightAware doesn't know it: ask for route and time (resend with dest + sched_dep).
        case needsManual(String)
        case server(String)

        var errorDescription: String? {
            switch self {
            case .pickLeg: "This flight number flies more than once that day. Pick your leg."
            case .needsManual(let m), .server(let m): m
            }
        }
    }

    private struct ErrorBody: Decodable {
        let error: String?
        let needs_manual: Bool?
        let legs: [Leg]?
    }

    /// Adds a flight through the `track-flight` Edge Function (FlightAware lookup on the server).
    /// Returns the new tracked flight's id.
    @discardableResult
    func track(_ request: TrackRequest) async throws -> UUID? {
        let response: TrackResponse
        do {
            response = try await client.functions.invoke(
                "track-flight",
                options: FunctionInvokeOptions(body: request)
            )
        } catch let FunctionsError.httpError(code, data) {
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            let message = body?.error ?? "Something went wrong (\(code))."
            if code == 409, let legs = body?.legs, !legs.isEmpty { throw TrackError.pickLeg(legs) }
            if code == 404, body?.needs_manual == true { throw TrackError.needsManual(message) }
            throw TrackError.server(message)
        }
        await refresh()
        return response.tracked_flight_id
    }

    /// Stops tracking a flight: deletes my tracked_flights row. The shared flight stays in the
    /// cache, and the sync stops polling it once nobody tracks it.
    func remove(_ trackedID: UUID) async {
        let before = mine
        mine.removeAll { $0.id == trackedID }
        do {
            try await client.from("tracked_flights").delete().eq("id", value: trackedID).execute()
            errorMessage = nil
        } catch {
            mine = before
            errorMessage = "Couldn't remove the flight: \(error.localizedDescription)"
        }
    }

    /// Seat and booking reference: private columns only the owner can read.
    func savePrivate(id: UUID, seat: String?, bookingRef: String?) async throws {
        struct Patch: Encodable { let seat: String?; let booking_ref: String? }
        try await client.from("tracked_flights")
            .update(Patch(seat: seat, booking_ref: bookingRef))
            .eq("id", value: id)
            .execute()
        await refresh()
    }

    /// The flight's track, oldest first (RLS lets owners and friends read active flights).
    func positions(for flightID: UUID) async throws -> [FlightPosition] {
        try await client.from("flight_positions")
            .select(FlightPosition.select)
            .eq("flight_id", value: flightID)
            .order("recorded_at", ascending: true)
            .limit(2000)
            .execute().value
    }

    /// Only the points recorded after `after` (the last observed point the app has), for the
    /// live screen's refresh, instead of the whole path every time.
    func positions(for flightID: UUID, after: Date) async throws -> [FlightPosition] {
        try await client.from("flight_positions")
            .select(FlightPosition.select)
            .eq("flight_id", value: flightID)
            .gt("recorded_at", value: after.formatted(.iso8601))
            .order("recorded_at", ascending: true)
            .limit(2000)
            .execute().value
    }

    private func isRecent(_ date: Date?) -> Bool {
        guard let date else { return false }
        return Date.now.timeIntervalSince(date) < 2 * 3600
    }
}
