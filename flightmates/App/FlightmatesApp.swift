import SwiftUI

@main
struct FlightmatesApp: App {
    @State private var session = Session()
    @State private var store = FlightStore()
    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.system

    init() {
        Typeface.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(store)
                .preferredColorScheme(appearance.scheme)
                .task { await session.start() }
        }
    }
}

/// Splash while the stored session loads, then sign in or the flights home.
struct RootView: View {
    @Environment(Session.self) private var session

    var body: some View {
        switch session.state {
        case .loading:
            ZStack {
                Palette.hero.ignoresSafeArea()
                AppMark(size: 72)
            }
        case .signedOut:
            SignInView()
        case .signedIn:
            FlightsView()
        }
    }
}
