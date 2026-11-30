import SwiftUI

/// "Add flight" sheet: flight number + date, looked up on FlightAware by the server.
/// Asks for the leg when the number flies more than once that day, and for the route
/// and time when FlightAware doesn't know the flight.
struct AddFlightView: View {
    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var flightNumber = ""
    @State private var date = Date.now
    @State private var seat = ""
    @State private var bookingRef = ""

    @State private var legs: [FlightStore.Leg] = []
    @State private var origin = ""
    @State private var manual = false
    @State private var dest = ""
    @State private var departure = Date.now

    @State private var working = false
    @State private var error: String?

    private var cleanNumber: String {
        flightNumber.uppercased().filter { !$0.isWhitespace }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Add flight").titleStyle()

                    group("Flight") {
                        input("5J 5039", text: $flightNumber, caps: .characters)
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                            .font(.outfit(16))
                    }

                    if !legs.isEmpty {
                        group("Which leg?") {
                            ForEach(legs) { leg in
                                Button { origin = leg.origin ?? ""; Task { await submit() } } label: {
                                    HStack {
                                        Text("\(leg.origin ?? "?") → \(leg.dest ?? "?")").font(.barlow(20))
                                        Spacer()
                                        if let t = leg.sched_dep { Text(t.prefix(16).replacingOccurrences(of: "T", with: " ")).font(.outfit(13)).foregroundStyle(Palette.muted) }
                                    }
                                    .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if manual {
                        group("Route") {
                            input("From (MNL)", text: $origin, caps: .characters)
                            input("To (NRT)", text: $dest, caps: .characters)
                            DatePicker("Departs", selection: $departure)
                                .font(.outfit(16))
                            Text("Departure time in your phone's time zone.")
                                .font(.outfit(12)).foregroundStyle(Palette.muted)
                        }
                    }

                    group("Optional") {
                        input("Seat", text: $seat, caps: .characters)
                        input("Booking reference", text: $bookingRef, caps: .characters)
                        Text("Only you can see your seat and booking reference.")
                            .font(.outfit(12)).foregroundStyle(Palette.muted)
                    }

                    if let error {
                        Text(error).font(.outfit(13)).foregroundStyle(.red)
                    }
                }
                .padding(16)
                .padding(.bottom, 90)
            }
            .background(Palette.bg)
            .foregroundStyle(Palette.ink)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .overlay(alignment: .bottom) {
                Button(working ? "Looking it up…" : "Track flight") { Task { await submit() } }
                    .buttonStyle(PillButtonStyle())
                    .disabled(cleanNumber.count < 3 || working || (manual && (origin.count != 3 || dest.count != 3)))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).sectionLabel()
            VStack(alignment: .leading, spacing: 12) { content() }.card()
        }
    }

    private func input(_ placeholder: String, text: Binding<String>, caps: TextInputAutocapitalization) -> some View {
        TextField(placeholder, text: text)
            .font(.outfit(17))
            .textInputAutocapitalization(caps)
            .autocorrectionDisabled()
            .frame(minHeight: 32)
    }

    private func submit() async {
        working = true; defer { working = false }
        var req = FlightStore.TrackRequest(flight_number: cleanNumber, service_date: Self.day(date))
        let o = origin.uppercased().trimmingCharacters(in: .whitespaces)
        if !o.isEmpty { req.origin_iata = o }
        if manual {
            req.dest_iata = dest.uppercased().trimmingCharacters(in: .whitespaces)
            req.sched_dep = departure.ISO8601Format()
        }
        if !seat.isEmpty { req.seat = seat.uppercased() }
        if !bookingRef.isEmpty { req.booking_ref = bookingRef.uppercased() }

        do {
            try await store.track(req)
            dismiss()
        } catch FlightStore.TrackError.pickLeg(let options) {
            legs = options; error = nil
        } catch FlightStore.TrackError.needsManual {
            legs = []; manual = true
            error = "FlightAware doesn't know this flight yet. Add the route and time and we'll keep checking."
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The date as picked, in the phone's calendar (the server reads it as the origin's local date).
    private static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
