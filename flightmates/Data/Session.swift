import Foundation
import Observation
import Supabase

/// Tracks whether someone is signed in. Google (via Supabase OAuth in a system web sheet),
/// with email one-time codes as a fallback. Sign in with Apple comes with the Apple Developer account.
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

    /// Opens Google sign-in in an ASWebAuthenticationSession; `authStateChanges` picks up the result.
    func signInWithGoogle() async throws {
        _ = try await auth.signInWithOAuth(provider: .google, redirectTo: Backend.authCallback)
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
