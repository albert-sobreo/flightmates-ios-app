import Foundation
import Observation
import Supabase

/// Tracks whether someone is signed in. Email one-time codes for now; Sign in with Apple
/// comes once there is an Apple Developer account.
@Observable
final class Session {
    enum State { case loading, signedOut, signedIn(User) }

    private(set) var state: State = .loading
    private let auth = Backend.client.auth

    func start() async {
        for await (_, session) in auth.authStateChanges {
            if let user = session?.user, !(session?.isExpired ?? true) {
                state = .signedIn(user)
            } else {
                state = .signedOut
            }
        }
    }

    func sendCode(to email: String) async throws {
        try await auth.signInWithOTP(email: email, shouldCreateUser: true)
    }

    func verify(email: String, code: String) async throws {
        try await auth.verifyOTP(email: email, token: code, type: .email)
    }

    func signOut() async {
        try? await auth.signOut()
    }
}
