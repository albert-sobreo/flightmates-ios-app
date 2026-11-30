import Foundation
import Supabase

/// Shared Supabase client. The publishable key is meant to ship in the app:
/// row-level security on every table decides what each signed-in user can read.
enum Backend {
    static let client = SupabaseClient(
        supabaseURL: URL(string: "https://dcuhqpszcmdjvzvhjnii.supabase.co")!,
        supabaseKey: "sb_publishable_Aco3lZDSjxIM9xIkc3LQNA_eIZi4l8D"
    )

    /// Where Supabase sends the browser back after Google sign-in. Must be listed under
    /// Authentication › URL Configuration › Redirect URLs in the Supabase dashboard.
    static let authCallback = URL(string: "flightmates://login-callback")!
}
