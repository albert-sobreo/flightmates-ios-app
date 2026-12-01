import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

// Shared by the app (which starts and updates the activity) and the widget extension
// (which draws it). Both targets compile this file, so keep it free of app-only types.

/// What the Live Activity is showing.
nonisolated enum FlightActivityPhase: String, Codable, Hashable, Sendable {
    /// Before departure: counting down to pushback.
    case countdown
    case taxi, cruise, approach, landed
}

#if canImport(ActivityKit)
/// One of my flights on the Lock Screen and in the Dynamic Island.
nonisolated struct FlightActivityAttributes: ActivityAttributes, Sendable {
    /// The parts that change while the flight is under way.
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        var phase: FlightActivityPhase
        /// Best known pushback and arrival (estimated, else scheduled).
        var departure: Date
        var arrival: Date
        var takeoff: Date?
        var landing: Date?
        /// Arrival delay against schedule in minutes (positive = late).
        var delayMinutes: Int?
        var depTerminal: String?
        var depGate: String?
        var arrTerminal: String?
        var arrGate: String?
        var baggageBelt: String?
    }

    var flightID: UUID
    /// "5J 5054"
    var flightNumber: String
    /// "5J"
    var airline: String
    var originCode: String
    var originCity: String
    var originTZ: String
    /// "PHT"
    var originZone: String
    var destCode: String
    var destCity: String
    var destTZ: String
    var destZone: String
}

extension FlightActivityAttributes.ContentState {
    /// When the progress bar starts filling: takeoff, else departure.
    var flightStart: Date { takeoff ?? departure }

    /// "12 min late", "On time", "8 min early".
    var delayText: String? {
        guard let m = delayMinutes else { return nil }
        if abs(m) < 5 { return "On time" }
        return m > 0 ? "\(m) min late" : "\(-m) min early"
    }

    var isLate: Bool { (delayMinutes ?? 0) >= 5 }
}
#endif

/// "08:40" (24-hour) in a time zone given by identifier. Used by the widget, which can't
/// reach the app's formatters.
nonisolated func activityClock(_ date: Date, tz: String) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: tz) ?? .current
    let c = cal.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}

/// "Sat, Dec 6" in a time zone given by identifier.
nonisolated func activityDay(_ date: Date, tz: String) -> String {
    var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "en_US_POSIX"))
        .weekday(.abbreviated).month(.abbreviated).day()
    style.timeZone = TimeZone(identifier: tz) ?? .current
    return date.formatted(style)
}
