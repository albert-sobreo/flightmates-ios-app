import SwiftUI

/// Settings, after the Settings artboard: profile card, display options, notifications, the
/// data source, and sign out.
struct SettingsView: View {
    @Environment(Session.self) private var session
    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var profiles = ProfileStore()

    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.system
    @AppStorage(SettingsKey.speedUnit) private var speedUnit = SpeedUnit.kmh
    @AppStorage(SettingsKey.timesHome) private var timesHome = false
    @AppStorage(SettingsKey.globeWhileCruising) private var globe = true
    @AppStorage(SettingsKey.liveActivities) private var liveActivities = true
    @AppStorage("friendAlerts") private var friendAlerts = false

    @State private var confirmingSignOut = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Back")
                    Text("Settings").titleStyle()
                }

                profileCard.appearIn(order: 0)

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Display")
                    GroupedCard {
                        Menu {
                            Picker("Times", selection: $timesHome) {
                                Text("Airport local time").tag(false)
                                Text("My time (\(Airport.zoneName(.current)))").tag(true)
                            }
                        } label: {
                            SettingsRow(title: "Times", subtitle: "How the flight timeline opens") {
                                valueLabel(timesHome ? "Home" : "Local")
                            }
                        }
                        Menu {
                            Picker("Units", selection: $speedUnit) {
                                ForEach(SpeedUnit.allCases) { Text($0.name).tag($0) }
                            }
                        } label: {
                            SettingsRow(title: "Units") { valueLabel("\(speedUnit.label) · ft") }
                        }
                        SettingsRow(title: "Globe while cruising", subtitle: "Map near takeoff and landing") {
                            toggle($globe, "Globe while cruising")
                        }
                    }
                    AppearancePicker(selection: $appearance)
                }
                .appearIn(order: 1)

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Notifications")
                    GroupedCard {
                        SettingsRow(title: "Live Activities", subtitle: "Lock Screen and Dynamic Island") {
                            toggle($liveActivities, "Live Activities")
                        }
                        SettingsRow(title: "Friends take off and land") {
                            toggle($friendAlerts, "Friends take off and land")
                        }
                    }
                }
                .appearIn(order: 2)

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Data")
                    GroupedCard {
                        SettingsRow(title: "Flight data", subtitle: "Schedules, delays and positions") {
                            HStack(spacing: 6) {
                                Circle().fill(Palette.ok).frame(width: 8, height: 8)
                                Text("FlightAware").font(.outfit(14)).foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
                .appearIn(order: 3)

                if let message = profiles.errorMessage {
                    Text(message).font(.outfit(13)).foregroundStyle(Palette.warnFg).padding(.horizontal, 4)
                }

                Button("Sign out") { confirmingSignOut = true }
                    .buttonStyle(PrimaryButtonStyle(background: Palette.chip, foreground: Palette.ink))
                    .padding(.top, 6)
                    .appearIn(order: 4)

                Text("Flightmates \(Bundle.main.shortVersion)")
                    .font(.outfit(12)).foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Palette.bg)
        .toolbar(.hidden, for: .navigationBar)
        .task { await profiles.load() }
        .onChange(of: friendAlerts) { _, on in Task { await profiles.setFriendAlerts(on) } }
        .onChange(of: liveActivities) {
            // Takes the activity down straight away when turned off, or brings it back.
            Task { await store.refresh() }
        }
        .confirmationDialog("Sign out of Flightmates?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await session.signOut() } }
        }
    }

    private var profileCard: some View {
        NavigationLink {
            ProfileView(profiles: profiles)
        } label: {
            HStack(spacing: 12) {
                Text(profiles.profile?.initials ?? "")
                    .font(.outfit(14, .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Palette.hero, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(profiles.profile?.displayName ?? "Your profile").font(.outfit(15, .semibold))
                        .foregroundStyle(Palette.ink)
                    Text(profileSummary).font(.outfit(12)).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 68)
            .cardBackground()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var profileSummary: String {
        guard let p = profiles.profile else { return "Name, username, home airport" }
        let home = p.homeAirportIata.map { "Home airport \($0)" } ?? "Set your home airport"
        return [home, p.username.map { "@\($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    private func valueLabel(_ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text).font(.outfit(14)).foregroundStyle(Palette.muted)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.muted)
        }
    }

    private func toggle(_ value: Binding<Bool>, _ label: String) -> some View {
        Toggle(label, isOn: value).labelsHidden().tint(Palette.ok)
    }
}

/// One settings row (`.row`): title and optional subtitle, something on the right.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.outfit(15, .semibold)).foregroundStyle(Palette.ink)
                if let subtitle { Text(subtitle).font(.outfit(12)).foregroundStyle(Palette.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}

/// System / Light / Dark segmented control (`.seg`).
private struct AppearancePicker: View {
    @Binding var selection: Appearance
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Appearance.allCases) { option in
                let on = option == selection
                Button {
                    withAnimation(.snappy(duration: 0.25)) { selection = option }
                } label: {
                    Text(option.label)
                        .font(.outfit(12, .semibold)).tracking(1.4).textCase(.uppercase)
                        .foregroundStyle(on ? Palette.ink : Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Palette.card)
                                    .shadow(color: Color(hex: 0x0C090C, opacity: 0.12), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityLabel("Appearance")
    }
}

extension Bundle {
    /// "1.0 (1)"
    var shortVersion: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
