import SwiftUI

/// Edit my name, username and home airport.
struct ProfileView: View {
    let profiles: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var username = ""
    @State private var home: String?
    @State private var homeLabel: String?
    @State private var search = ""
    @State private var results: [AirportOption] = []
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Back")
                    Text("Profile").titleStyle()
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "You")
                    field("Name", text: $name, icon: "person")
                        .textContentType(.name)
                    field("username", text: $username, icon: "at")
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                    Text("Friends find you by your username.")
                        .font(.outfit(12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Home airport", note: home)
                    if let home {
                        GroupedCard {
                            SettingsRow(title: home, subtitle: homeLabel) {
                                Button("Clear") { self.home = nil; homeLabel = nil }
                                    .font(.outfit(13, .semibold))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }
                    field("Search code or city", text: $search, icon: "magnifyingglass")
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !results.isEmpty {
                        GroupedCard {
                            ForEach(results) { a in
                                Button {
                                    home = a.iata
                                    homeLabel = "\(a.city) · \(a.name)"
                                    search = ""
                                    results = []
                                } label: {
                                    SettingsRow(title: "\(a.iata)  \(a.city)", subtitle: a.name) {
                                        if a.iata == home {
                                            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(Palette.ink)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Text("Used for your home time zone and the next-flight countdown.")
                        .font(.outfit(12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
                }

                if let error {
                    Text(error).font(.outfit(13)).foregroundStyle(Palette.warnFg).padding(.horizontal, 4)
                }

                Button(saving ? "Saving…" : "Save") { Task { await save() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(saving)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg)
        .toolbar(.hidden, for: .navigationBar)
        .animation(.snappy, value: results)
        .onAppear(perform: fill)
        .task(id: search) {
            // Small pause so each keystroke doesn't fire a query.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            results = await profiles.searchAirports(search)
        }
    }

    private func fill() {
        guard !loaded, let p = profiles.profile else { return }
        loaded = true
        name = p.displayName ?? ""
        username = p.username ?? ""
        home = p.homeAirportIata
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            try await profiles.save(displayName: name, username: username, homeAirport: home)
            error = nil
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func field(_ placeholder: String, text: Binding<String>, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.muted)
                .frame(width: 20)
            TextField(placeholder, text: text)
                .font(.outfit(15, .medium))
                .foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
