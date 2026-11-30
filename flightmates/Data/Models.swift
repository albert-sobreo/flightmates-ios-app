import Foundation

/// Mirrors `public.flight_stage`.
enum FlightStage: String, Codable, CaseIterable, Sendable {
    case scheduled, taxiOut = "taxi_out", cruise, approach, landed, cancelled, diverted

    /// Taxiing, airborne or landed but not yet at the gate — the window friends can see.
    var isActive: Bool {
        switch self {
        case .taxiOut, .cruise, .approach: true
        default: false
        }
    }

    var label: String {
        switch self {
        case .scheduled: "Scheduled"
        case .taxiOut: "Taxiing"
        case .cruise: "Cruising"
        case .approach: "Approach"
        case .landed: "Landed"
        case .cancelled: "Cancelled"
        case .diverted: "Diverted"
        }
    }
}

struct Airport: Codable, Hashable, Sendable {
    let iata: String
    let name: String
    let city: String
    let tz: String
    let lat: Double
    let lon: Double

    var timeZone: TimeZone { TimeZone(identifier: tz) ?? .current }
}

/// A row of the shared `flights` cache, with its airports joined.
struct Flight: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let flightNumber: String
    let airlineIata: String
    let stage: FlightStage
    let schedDep: Date?
    let schedArr: Date?
    let estDep: Date?
    let estArr: Date?
    let actualTakeoff: Date?
    let actualLanding: Date?
    let depTerminal: String?
    let depGate: String?
    let arrTerminal: String?
    let arrGate: String?
    let baggageBelt: String?
    let aircraftType: String?
    let origin: Airport
    let dest: Airport

    enum CodingKeys: String, CodingKey {
        case id, stage, origin, dest
        case flightNumber = "flight_number"
        case airlineIata = "airline_iata"
        case schedDep = "sched_dep", schedArr = "sched_arr"
        case estDep = "est_dep", estArr = "est_arr"
        case actualTakeoff = "actual_takeoff", actualLanding = "actual_landing"
        case depTerminal = "dep_terminal", depGate = "dep_gate"
        case arrTerminal = "arr_terminal", arrGate = "arr_gate"
        case baggageBelt = "baggage_belt"
        case aircraftType = "aircraft_type"
    }

    /// Best known departure / arrival time.
    var departure: Date? { estDep ?? schedDep }
    var arrival: Date? { estArr ?? schedArr }

    /// Minutes late against schedule (positive = late), if both are known.
    var delayMinutes: Int? {
        guard let s = schedDep, let e = estDep else { return nil }
        return Int((e.timeIntervalSince(s) / 60).rounded())
    }

    /// PostgREST select for a flight with both airports.
    static let select = """
        id, flight_number, airline_iata, stage, sched_dep, sched_arr, est_dep, est_arr,
        actual_takeoff, actual_landing, dep_terminal, dep_gate, arr_terminal, arr_gate,
        baggage_belt, aircraft_type,
        origin:airports!flights_origin_iata_fkey(iata, name, city, tz, lat, lon),
        dest:airports!flights_dest_iata_fkey(iata, name, city, tz, lat, lon)
        """
}

/// One of my tracked flights (only I can read seat and booking ref).
struct TrackedFlight: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let role: String
    let seat: String?
    let bookingRef: String?
    let notify: Bool
    let flight: Flight

    enum CodingKeys: String, CodingKey {
        case id, role, seat, notify, flight
        case bookingRef = "booking_ref"
    }

    static let select = "id, role, seat, booking_ref, notify, flight:flights(\(Flight.select))"
}

/// A friend's active flight, from the `friend_flights` view (no private columns).
struct FriendFlight: Codable, Identifiable, Hashable, Sendable {
    let userId: UUID
    let username: String?
    let displayName: String?
    let flightId: UUID
    let flightNumber: String
    let originIata: String
    let destIata: String
    let stage: FlightStage
    let estArr: Date?
    let schedArr: Date?

    var id: String { "\(userId)-\(flightId)" }
    var name: String { displayName ?? username ?? "Friend" }

    enum CodingKeys: String, CodingKey {
        case username, stage
        case userId = "user_id"
        case displayName = "display_name"
        case flightId = "flight_id"
        case flightNumber = "flight_number"
        case originIata = "origin_iata"
        case destIata = "dest_iata"
        case estArr = "est_arr"
        case schedArr = "sched_arr"
    }
}

extension Date {
    /// "08:40" in an airport's own time zone (the design shows both ends in local time).
    func clock(in tz: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        style.timeZone = tz
        return formatted(style)
    }
}
