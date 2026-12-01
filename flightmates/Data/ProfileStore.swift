import Foundation
import Observation
import Supabase

/// My row of `profiles`.
struct Profile: Codable, Hashable, Sendable {
    let id: UUID
    var username: String?
    var displayName: String?
    var homeAirportIata: String?

    enum CodingKeys: String, CodingKey {
        case id, username
        case displayName = "display_name"
        case homeAirportIata = "home_airport_iata"
    }

    /// "JS" from "Jan Sobreo", else the first two letters of the username.
    var initials: String {
        let words = (displayName ?? "").split(separator: " ").filter { !$0.isEmpty }
        if words.count >= 2 { return "\(words.first!.prefix(1))\(words.last!.prefix(1))".uppercased() }
        if let w = words.first { return String(w.prefix(2)).uppercased() }
        return String((username ?? "?").prefix(2)).uppercased()
    }
}

/// An airport row for the home airport search.
struct AirportOption: Codable, Hashable, Identifiable, Sendable {
    let iata: String
    let name: String
    let city: String
    let countryCode: String?
    var id: String { iata }

    enum CodingKeys: String, CodingKey {
        case iata, name, city
        case countryCode = "country_code"
    }
}

/// Loads and saves my profile, and the friends take-off/landing alerts switch.
@Observable
final class ProfileStore {
    private(set) var profile: Profile?
    var errorMessage: String?

    private let client = Backend.client

    func load() async {
        do {
            let uid = try await client.auth.session.user.id
            profile = try await client.from("profiles")
                .select("id, username, display_name, home_airport_iata")
                .eq("id", value: uid)
                .single()
                .execute().value
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    enum SaveError: LocalizedError {
        case badUsername, usernameTaken, other(String)

        var errorDescription: String? {
            switch self {
            case .badUsername: "Usernames are 3 to 24 characters: lowercase letters, numbers, dots and underscores."
            case .usernameTaken: "That username is taken. Try another one."
            case .other(let m): m
            }
        }
    }

    /// Saves name, username and home airport. Empty strings clear the field.
    func save(displayName: String, username: String, homeAirport: String?) async throws {
        guard let id = profile?.id else { return }
        let name = displayName.trimmingCharacters(in: .whitespaces)
        let user = username.trimmingCharacters(in: .whitespaces).lowercased()
        if !user.isEmpty, user.range(of: "^[a-z0-9_.]{3,24}$", options: .regularExpression) == nil {
            throw SaveError.badUsername
        }
        struct Patch: Encodable { let display_name: String?; let username: String?; let home_airport_iata: String? }
        do {
            try await client.from("profiles")
                .update(Patch(display_name: name.isEmpty ? nil : name,
                              username: user.isEmpty ? nil : user,
                              home_airport_iata: homeAirport))
                .eq("id", value: id)
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {
            throw SaveError.usernameTaken
        } catch {
            throw SaveError.other(error.localizedDescription)
        }
        await load()
    }

    /// Airports matching a code or city ("MNL", "manila"), with real IATA codes first.
    func searchAirports(_ text: String) async -> [AirportOption] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        let safe = q.replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: "%", with: "")
        do {
            let rows: [AirportOption] = try await client.from("airports")
                .select("iata, name, city, country_code")
                .or("iata.ilike.\(safe)%,city.ilike.%\(safe)%,name.ilike.%\(safe)%")
                .limit(25)
                .execute().value
            let upper = q.uppercased()
            return rows.sorted { a, b in
                (a.iata == upper ? 0 : 1, a.city) < (b.iata == upper ? 0 : 1, b.city)
            }
        } catch {
            return []
        }
    }

    /// Turns take-off and landing alerts on or off for every current friend (rows in
    /// `friend_alerts`). New friends pick up the setting when they're added.
    func setFriendAlerts(_ on: Bool) async {
        do {
            let uid = try await client.auth.session.user.id
            if on {
                struct Friendship: Decodable { let user_a: UUID; let user_b: UUID }
                let rows: [Friendship] = try await client.from("friendships")
                    .select("user_a, user_b")
                    .eq("status", value: "accepted")
                    .execute().value
                struct Alert: Encodable { let user_id: UUID; let friend_id: UUID }
                let alerts = rows.map { Alert(user_id: uid, friend_id: $0.user_a == uid ? $0.user_b : $0.user_a) }
                if !alerts.isEmpty {
                    try await client.from("friend_alerts").upsert(alerts, ignoreDuplicates: true).execute()
                }
            } else {
                try await client.from("friend_alerts").delete().eq("user_id", value: uid).execute()
            }
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't change friend alerts: \(error.localizedDescription)"
        }
    }
}
