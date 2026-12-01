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
    let actualOffBlock: Date?
    let actualTakeoff: Date?
    let actualLanding: Date?
    let actualOnBlock: Date?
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
        case actualOffBlock = "actual_off_block", actualOnBlock = "actual_on_block"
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
        actual_off_block, actual_takeoff, actual_landing, actual_on_block, dep_terminal, dep_gate, arr_terminal, arr_gate,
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

extension Flight {
    /// "PR 425" (airline code, space, number), as the design writes flight numbers.
    var displayNumber: String { spacedFlightNumber(flightNumber) }

    /// Share of the flight flown, 0...1, from takeoff (or departure) to the best arrival time.
    func progress(at now: Date = .now) -> Double {
        guard let start = actualTakeoff ?? departure, let end = arrival, end > start else { return 0 }
        return min(max(now.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
    }

    /// Arrival delay in minutes against schedule (positive = late).
    var arrivalDelayMinutes: Int? {
        guard let s = schedArr, let e = estArr else { return nil }
        return Int((e.timeIntervalSince(s) / 60).rounded())
    }

    /// "12 min late", "On time", "8 min early".
    static func delayText(_ minutes: Int?) -> String? {
        guard let m = minutes else { return nil }
        if abs(m) < 5 { return "On time" }
        return m > 0 ? "\(m) min late" : "\(-m) min early"
    }

    /// "Manila T3" for an end of the flight.
    func place(_ end: Airport, terminal: String?) -> String {
        [end.city, terminal.map { "T\($0)" }].compactMap { $0 }.joined(separator: " ")
    }
}

extension Airport {
    /// Short zone name the design shows next to times ("PHT", "JST").
    var zoneAbbreviation: String { Self.zoneName(timeZone) }

    /// Short name for any zone ("PHT"), falling back to the system abbreviation.
    static func zoneName(_ zone: TimeZone) -> String {
        zoneNames[zone.identifier] ?? zone.abbreviation() ?? ""
    }

    private static let zoneNames: [String: String] = [
        "Asia/Manila": "PHT", "Asia/Tokyo": "JST", "Asia/Seoul": "KST", "Asia/Singapore": "SGT",
        "Asia/Hong_Kong": "HKT", "Asia/Macau": "CST", "Asia/Taipei": "CST", "Asia/Shanghai": "CST",
        "Asia/Bangkok": "ICT", "Asia/Ho_Chi_Minh": "ICT", "Asia/Kuala_Lumpur": "MYT",
        "Asia/Kuching": "MYT", "Asia/Jakarta": "WIB", "Asia/Makassar": "WITA", "Asia/Dubai": "GST",
        "Asia/Kolkata": "IST", "Pacific/Guam": "ChST",
    ]
}

extension Date {
    /// "08:40" (24-hour) in an airport's own time zone; the design shows both ends in local time.
    func clock(in tz: TimeZone) -> String {
        DateFormatters.get("HH:mm", tz).string(from: self)
    }

    /// "Sat, Dec 6" in a given zone.
    func dayLabel(in tz: TimeZone) -> String {
        DateFormatters.get("EEE, MMM d", tz).string(from: self)
    }
}

/// DateFormatter is expensive to create and every time tile asks for one, so keep one per
/// format and zone.
private enum DateFormatters {
    private static var cache: [String: DateFormatter] = [:]

    static func get(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let key = format + "|" + tz.identifier
        if let f = cache[key] { return f }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        f.timeZone = tz
        cache[key] = f
        return f
    }
}

/// "PR425" -> "PR 425", "5J5039" -> "5J 5039" (two-character airline code, then the number).
func spacedFlightNumber(_ n: String) -> String {
    guard n.count > 2, !n.contains(" ") else { return n }
    return "\(n.prefix(2)) \(n.dropFirst(2))"
}

/// "1h 28m", "22m", "3d 4h".
func durationText(_ seconds: TimeInterval) -> String {
    let m = max(Int(seconds / 60), 0)
    if m >= 48 * 60 { return "\(m / 1440)d \((m % 1440) / 60)h" }
    if m >= 60 { return String(format: "%dh %02dm", m / 60, m % 60) }
    return "\(m)m"
}

/// A row of `flight_positions`: observed from FlightAware, or predicted during coverage gaps.
struct FlightPosition: Codable, Identifiable, Hashable, Sendable {
    let id: Int64
    let recordedAt: Date
    let lat: Double
    let lon: Double
    let altitudeFt: Int?
    let groundSpeedKt: Int?
    let trackDeg: Int?
    let verticalSpeedFpm: Int?
    let source: String

    var isPredicted: Bool { source == "predicted" }

    enum CodingKeys: String, CodingKey {
        case id, lat, lon, source
        case recordedAt = "recorded_at"
        case altitudeFt = "altitude_ft"
        case groundSpeedKt = "ground_speed_kt"
        case trackDeg = "track_deg"
        case verticalSpeedFpm = "vertical_speed_fpm"
    }

    static let select = "id, recorded_at, lat, lon, altitude_ft, ground_speed_kt, track_deg, vertical_speed_fpm, source"
}
