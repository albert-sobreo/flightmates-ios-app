import SwiftUI

/// "Add flight" sheet, after the AddFlight artboard: the flight number on split-flap tiles,
/// airline and date chips, then FlightAware lookup on the server. Asks for the leg when the
/// number flies more than once that day, and for the route and time when FlightAware doesn't
/// know the flight. On success it moves to "Flight added".
struct AddFlightView: View {
    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum Day: Hashable { case today, tomorrow, pick }

    @State private var flightNumber = ""
    @State private var day: Day = .today
    @State private var pickedDate = Date.now
    @FocusState private var numberFocused: Bool

    @State private var legs: [FlightStore.Leg] = []
    @State private var origin = ""
    @State private var manual = false
    @State private var dest = ""
    @State private var departure = Date.now

    @State private var working = false
    @State private var error: String?
    @State private var added: UUID?

    private static let airlines = ["5J", "PR", "Z2", "TR", "DG"]

    private var cleanNumber: String { flightNumber.uppercased().filter { $0.isLetter || $0.isNumber } }
    private var date: Date {
        switch day {
        case .today: .now
        case .tomorrow: Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        case .pick: pickedDate
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .bold))
                        }
                        .buttonStyle(IconButtonStyle())
                        .accessibilityLabel("Close")
                        Text("Add flight").titleStyle()
                    }

                    numberCard
                    airlineChips
                    dateChips

                    if !legs.isEmpty { legPicker }
                    if manual { manualRoute }

                    if let error {
                        Text(error).font(.outfit(13)).foregroundStyle(Palette.warnFg).padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 110)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.bg)
            .foregroundStyle(Palette.ink)
            .overlay(alignment: .bottom) {
                Button { Task { await submit() } } label: {
                    HStack(spacing: 10) {
                        if working { ProgressView().tint(Palette.onInk) } else { Image(systemName: "plus").font(.system(size: 17, weight: .semibold)) }
                        Text(working ? "Looking it up" : "Add flight")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(cleanNumber.count < 3 || working || (manual && (origin.count != 3 || dest.count != 3)))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .navigationDestination(item: $added) { FlightAddedView(trackedID: $0, onDone: { dismiss() }) }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { numberFocused = true }
        }
    }

    // MARK: Pieces

    private var numberCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Flight number").sectionLabel()
            HStack(spacing: 4) {
                if cleanNumber.isEmpty {
                    Text("5J 5054").font(.barlow(40, bold: false)).foregroundStyle(Palette.muted.opacity(0.5))
                } else {
                    SplitFlap(text: spacedFlightNumber(cleanNumber), size: .large, quick: true)
                }
                Caret().opacity(numberFocused ? 1 : 0)
            }
            .frame(height: 52)
        }
        .card(radius: 22)
        .overlay {
            TextField("Flight number", text: $flightNumber)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .focused($numberFocused)
                .opacity(0.02)
                .onChange(of: flightNumber) { _, new in
                    let c = new.uppercased().filter { $0.isLetter || $0.isNumber }
                    if c.count > 7 { flightNumber = String(c.prefix(7)) }
                    resetLookup()
                }
        }
        .contentShape(Rectangle())
        .onTapGesture { numberFocused = true }
    }

    private var airlineChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.airlines, id: \.self) { code in
                    let on = cleanNumber.hasPrefix(code)
                    Button {
                        let digits = cleanNumber.count > 2 && cleanNumber.prefix(2).contains(where: \.isLetter)
                            ? String(cleanNumber.dropFirst(2)) : cleanNumber.filter(\.isNumber)
                        flightNumber = code + digits
                        numberFocused = true
                    } label: {
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3).fill(Color(hex: AirlineTile.colors[code] ?? 0x79697B))
                                .frame(width: 10, height: 10)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.4), lineWidth: 1))
                            Text(code)
                        }
                    }
                    .buttonStyle(ChipStyle(selected: on))
                }
            }
        }
        .scrollClipDisabled()
    }

    private var dateChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Date").sectionLabel().padding(.horizontal, 4)
            HStack(spacing: 8) {
                chip("Today", .today)
                chip("Tomorrow", .tomorrow)
                chip(day == .pick ? pickedDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) : "Pick date", .pick)
            }
            if day == .pick {
                DatePicker("Date", selection: $pickedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Palette.ink)
                    .card(padding: 8)
                    .onChange(of: pickedDate) { resetLookup() }
            }
        }
    }

    private func chip(_ title: String, _ value: Day) -> some View {
        Button(title) { day = value; resetLookup() }
            .buttonStyle(ChipStyle(selected: day == value))
    }

    private var legPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(legs.count) flights found").sectionLabel()
                Spacer()
                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.outfit(12)).foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 4)
            Text("This number flies more than once that day. Pick yours.")
                .font(.outfit(13)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
            ForEach(legs) { leg in
                let selected = origin == (leg.origin ?? "")
                Button { origin = leg.origin ?? "" } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            AirlineTile(code: String(cleanNumber.prefix(2)))
                            Text(spacedFlightNumber(cleanNumber)).font(.outfit(15, .semibold))
                            Spacer()
                            if let t = leg.departureDate {
                                Text("Departs \(t.formatted(date: .omitted, time: .shortened))")
                                    .font(.outfit(12, .semibold))
                                    .padding(.horizontal, 10).frame(height: 26)
                                    .background(Palette.chip, in: Capsule())
                            }
                        }
                        HStack {
                            Text(leg.origin ?? "?").font(.barlow(34, bold: false))
                            Spacer()
                            Image(systemName: "airplane").foregroundStyle(Palette.muted)
                            Spacer()
                            Text(leg.dest ?? "?").font(.barlow(34, bold: false))
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .cardBackground()
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Palette.ink, lineWidth: selected ? 2 : 0))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var manualRoute: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add it yourself").sectionLabel().padding(.horizontal, 4)
            Text("FlightAware doesn't have this flight yet. Add the route and time and we'll keep checking.")
                .font(.outfit(13)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
            GroupedCard {
                field("From", placeholder: "MNL", text: $origin)
                field("To", placeholder: "NRT", text: $dest)
                DatePicker("Departs", selection: $departure)
                    .font(.outfit(15, .semibold))
                    .padding(.horizontal, 14).frame(minHeight: 58)
            }
        }
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack {
            Text(label).font(.outfit(15, .semibold))
            Spacer()
            TextField(placeholder, text: text)
                .font(.barlow(22, bold: false))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .frame(width: 90)
        }
        .padding(.horizontal, 14).frame(minHeight: 58)
    }

    // MARK: Actions

    private func resetLookup() {
        legs = []; manual = false; origin = ""; dest = ""; error = nil
    }

    private func submit() async {
        working = true; defer { working = false }
        var req = FlightStore.TrackRequest(flight_number: cleanNumber, service_date: Self.dayString(date))
        let o = origin.uppercased().trimmingCharacters(in: .whitespaces)
        if !o.isEmpty { req.origin_iata = o }
        if manual {
            req.dest_iata = dest.uppercased().trimmingCharacters(in: .whitespaces)
            req.sched_dep = departure.ISO8601Format()
        }
        do {
            added = try await store.track(req)
            if added == nil { dismiss() }
        } catch FlightStore.TrackError.pickLeg(let options) {
            legs = options; error = nil; numberFocused = false
        } catch FlightStore.TrackError.needsManual {
            legs = []; manual = true; error = nil; numberFocused = false
            departure = date
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The date as picked, in the phone's calendar (the server reads it as the origin's local date).
    private static func dayString(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Blinking yellow text caret beside the split-flap number.
private struct Caret: View {
    @State private var on = true

    var body: some View {
        RoundedRectangle(cornerRadius: 2).fill(Palette.accent)
            .frame(width: 3, height: 44)
            .padding(.leading, 4)
            .opacity(on ? 1 : 0)
            .onAppear {
                withAnimation(.linear(duration: 0.01).delay(0.5).repeatForever(autoreverses: true)) { on = false }
            }
    }
}

extension FlightStore.Leg {
    var departureDate: Date? {
        guard let s = sched_dep else { return nil }
        return (try? Date(s, strategy: .iso8601)) ?? ISO8601DateFormatter().date(from: s)
    }
}

// MARK: - Flight added

/// After the AddFlightDone artboard: dark summary card with a countdown on split-flap tiles,
/// the friends visibility note, and the private seat and booking reference.
struct FlightAddedView: View {
    let trackedID: UUID
    let onDone: () -> Void

    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var back
    @State private var seat = ""
    @State private var bookingRef = ""
    @State private var saving = false
    @State private var error: String?

    private var tracked: TrackedFlight? { store.mine.first { $0.id == trackedID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Button { back() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                    }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Back")
                    Text("Flight added").titleStyle()
                }

                if let flight = tracked?.flight { summary(flight) }

                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "person.2").font(.system(size: 16, weight: .medium)).padding(.top, 1)
                    Text("Your friends will see this flight from pushback until you reach the gate. Before and after, it stays private.")
                        .font(.outfit(13)).lineSpacing(3)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.chip, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Only you see these").sectionLabel().padding(.horizontal, 4)
                    GroupedCard {
                        privateRow("Seat", text: $seat)
                        privateRow("Booking ref", text: $bookingRef)
                    }
                }

                if let error { Text(error).font(.outfit(13)).foregroundStyle(Palette.warnFg) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 110)
        }
        .background(Palette.bg)
        .foregroundStyle(Palette.ink)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) {
            Button(saving ? "Saving" : "Done") { Task { await done() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saving)
                .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .onAppear {
            seat = tracked?.seat ?? ""
            bookingRef = tracked?.bookingRef ?? ""
        }
    }

    private func summary(_ flight: Flight) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    AirlineTile(code: flight.airlineIata)
                    VStack(alignment: .leading, spacing: 0) {
                        Text([flight.displayNumber, flight.departure.map { relativeDay($0, tz: flight.origin.timeZone) }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.outfit(15, .semibold))
                        Text("\(flight.place(flight.origin, terminal: flight.depTerminal)) to \(flight.place(flight.dest, terminal: flight.arrTerminal))")
                            .font(.outfit(12)).foregroundStyle(Palette.heroMuted)
                    }
                }
                HStack(spacing: 12) {
                    Text(flight.origin.iata).font(.barlow(48, bold: false))
                    RouteArc(progress: 0).frame(height: 30)
                    Text(flight.dest.iata).font(.barlow(48, bold: false))
                }
                HStack {
                    if flight.stage == .scheduled, let dep = flight.departure, dep > context.date {
                        Text("Departs in").font(.outfit(13)).foregroundStyle(Palette.heroMuted)
                        Spacer()
                        countdown(dep.timeIntervalSince(context.date))
                    } else {
                        Text(flight.stage == .scheduled ? "Departing" : flight.stage.label)
                            .font(.outfit(13)).foregroundStyle(Palette.heroMuted)
                        Spacer()
                        if let arr = flight.arrival {
                            Text("Lands \(arr.clock(in: flight.dest.timeZone)) \(flight.dest.zoneAbbreviation)")
                                .font(.barlow(20))
                        }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .background {
            ZStack {
                Palette.hero
                RadialGradient(colors: [Palette.mauve, Palette.mauve.opacity(0)], center: UnitPoint(x: 0.88, y: -0.1), startRadius: 0, endRadius: 260)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    /// "06 h 23 m" on light split-flap tiles; days when it's far out.
    private func countdown(_ seconds: TimeInterval) -> some View {
        let m = Int(seconds / 60)
        let (a, ua, b, ub) = m >= 1440
            ? (m / 1440, "d", (m % 1440) / 60, "h")
            : (m / 60, "h", m % 60, "m")
        return HStack(spacing: 4) {
            SplitFlap(text: String(format: "%02d", a), inverted: true)
            Text(ua).font(.barlow(18, bold: false)).foregroundStyle(Color(hex: 0xA89BAA))
            SplitFlap(text: String(format: "%02d", b), inverted: true)
            Text(ub).font(.barlow(18, bold: false)).foregroundStyle(Color(hex: 0xA89BAA))
        }
    }

    private func relativeDay(_ d: Date, tz: TimeZone) -> String {
        var cal = Calendar.current
        cal.timeZone = tz
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        return d.dayLabel(in: tz)
    }

    private func privateRow(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label).font(.outfit(15, .semibold))
            Spacer()
            TextField("Add", text: text)
                .font(.outfit(15, .medium))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .frame(width: 120)
        }
        .padding(.horizontal, 14).frame(minHeight: 58)
    }

    private func done() async {
        let s = seat.trimmingCharacters(in: .whitespaces).uppercased()
        let b = bookingRef.trimmingCharacters(in: .whitespaces).uppercased()
        if s != (tracked?.seat ?? "") || b != (tracked?.bookingRef ?? "") {
            saving = true; defer { saving = false }
            do {
                try await store.savePrivate(id: trackedID, seat: s.isEmpty ? nil : s, bookingRef: b.isEmpty ? nil : b)
            } catch {
                self.error = error.localizedDescription
                return
            }
        }
        onDone()
    }
}
