import SwiftUI

/// Settings kept on this phone (UserDefaults). Views read them with `@AppStorage(key)`;
/// plain code reads them through the `current` helpers.
enum SettingsKey {
    static let appearance = "appearance"
    static let speedUnit = "speedUnit"
    static let timesHome = "timesHome"
    static let globeWhileCruising = "globeWhileCruising"
    static let liveActivities = "liveActivities"
}

/// System / Light / Dark.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Ground speed unit. Altitude stays in feet everywhere, as in aviation.
enum SpeedUnit: String, CaseIterable, Identifiable {
    case kmh, kt, mph

    var id: String { rawValue }

    var label: String {
        switch self {
        case .kmh: "km/h"
        case .kt: "kt"
        case .mph: "mph"
        }
    }

    var name: String {
        switch self {
        case .kmh: "Kilometres per hour"
        case .kt: "Knots"
        case .mph: "Miles per hour"
        }
    }

    /// Converts a ground speed in knots (what FlightAware gives) to this unit, rounded.
    func value(fromKnots kt: Int) -> Int {
        switch self {
        case .kmh: Int((Double(kt) * 1.852).rounded())
        case .kt: kt
        case .mph: Int((Double(kt) * 1.15078).rounded())
        }
    }

    /// "870 km/h"
    func text(fromKnots kt: Int) -> String { "\(value(fromKnots: kt).formatted()) \(label)" }

    static var current: SpeedUnit {
        UserDefaults.standard.string(forKey: SettingsKey.speedUnit).flatMap(SpeedUnit.init) ?? .kmh
    }
}

enum AppSettings {
    /// Show the globe while cruising (otherwise the map stays on the whole flight).
    static var globeWhileCruising: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.globeWhileCruising) as? Bool ?? true
    }

    /// Live Activities on the Lock Screen and Dynamic Island.
    static var liveActivities: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.liveActivities) as? Bool ?? true
    }

    /// The timeline opens in my home time zone instead of each airport's local time.
    static var timesHome: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.timesHome)
    }
}
