import Foundation
import Observation
import Supabase

/// Tracks whether someone is signed in. Email and password for now (no emails sent);
/// Sign in with Apple comes once there is an Apple Developer account.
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

    func signIn(email: String, password: String) async throws {
        _ = try await auth.signIn(email: email, password: password)
    }

    /// With "Confirm email" off in Supabase, sign-up returns a session straight away.
    func signUp(email: String, password: String) async throws {
        _ = try await auth.signUp(email: email, password: password)
    }

    /// Google through Supabase's own OAuth flow, in a system web sheet. No Google SDK and no
    /// URL scheme needed: the sheet hands the callback straight back. Supabase must allow the
    /// redirect `flightmates://login-callback` (Auth › URL Configuration).
    func signInWithGoogle() async throws {
        _ = try await auth.signInWithOAuth(provider: .google,
                                           redirectTo: URL(string: "flightmates://login-callback"))
    }

    func signOut() async {
        try? await auth.signOut()
    }
}
