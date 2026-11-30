import AuthenticationServices
import SwiftUI

/// Welcome + sign in with an emailed 6-digit code. Styled after Onboarding · 1 Welcome.
struct SignInView: View {
    @Environment(Session.self) private var session

    @State private var email = ""
    @State private var code = ""
    @State private var codeSent = false
    @State private var usingEmail = false
    @State private var working = false
    @State private var error: String?

    var body: some View {
        ZStack(alignment: .bottom) {
            background
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    AppMark(size: 36)
                    Text("Flightmates").font(.barlow(24)).textCase(.uppercase).tracking(1)
                }
                Text("Every flight, yours and your friends'.")
                    .font(.barlow(32)).textCase(.uppercase)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Live positions, local times at both ends, and a ping when someone takes off or lands.")
                    .font(.outfit(15)).foregroundStyle(Color(hex: 0xCFC4D1))

                if !usingEmail {
                    Button { Task { await google() } } label: {
                        HStack(spacing: 10) {
                            GoogleMark().frame(width: 20, height: 20)
                            Text(working ? "Opening Google…" : "Continue with Google")
                        }
                    }
                    .buttonStyle(PillButtonStyle(background: .white, foreground: Color(hex: 0x0C090C)))
                    .disabled(working)
                    Button("Use email instead") { usingEmail = true; error = nil }
                        .font(.outfit(14, .medium)).frame(maxWidth: .infinity, minHeight: 44)
                } else if codeSent {
                    field("6-digit code", text: $code, keyboard: .numberPad, content: .oneTimeCode)
                    Button(working ? "Checking…" : "Sign in") { Task { await verify() } }
                        .buttonStyle(PillButtonStyle(background: .white, foreground: Color(hex: 0x0C090C)))
                        .disabled(code.count < 6 || working)
                    Button("Use a different email") { codeSent = false; code = "" }
                        .font(.outfit(14, .medium)).frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    field("you@example.com", text: $email, keyboard: .emailAddress, content: .emailAddress)
                    Button(working ? "Sending…" : "Email me a code") { Task { await send() } }
                        .buttonStyle(PillButtonStyle(background: .white, foreground: Color(hex: 0x0C090C)))
                        .disabled(!email.contains("@") || working)
                    Button("Back to Google sign in") { usingEmail = false; error = nil }
                        .font(.outfit(14, .medium)).frame(maxWidth: .infinity, minHeight: 44)
                }
                if let error {
                    Text(error).font(.outfit(13)).foregroundStyle(Palette.accent)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 20)
            .glassEffect(.regular.tint(Color(hex: 0x1D161E, opacity: 0.5)), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
            .padding(12)
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var background: some View {
        ZStack {
            Palette.hero
            RadialGradient(colors: [Palette.mauve, .clear], center: UnitPoint(x: 0.92, y: -0.08), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color(hex: 0x3A2F3C), .clear], center: UnitPoint(x: 0.5, y: 1.08), startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }

    private func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType, content: UITextContentType) -> some View {
        TextField(placeholder, text: text)
            .font(.outfit(17))
            .keyboardType(keyboard)
            .textContentType(content)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 18)
            .frame(minHeight: 54)
            .background(Color.white.opacity(0.12), in: Capsule())
    }

    private func google() async {
        working = true; defer { working = false }
        do {
            try await session.signInWithGoogle()
            error = nil
        } catch ASWebAuthenticationSessionError.canceledLogin {
            // The person closed the Google sheet; not an error worth showing.
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send() async {
        working = true; defer { working = false }
        do {
            try await session.sendCode(to: email.trimmingCharacters(in: .whitespaces))
            codeSent = true; error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func verify() async {
        working = true; defer { working = false }
        do {
            try await session.verify(email: email.trimmingCharacters(in: .whitespaces), code: code)
            error = nil
        } catch { self.error = "That code didn't work. Check the latest email and try again." }
    }
}

/// Google's four-color "G", drawn as arcs so no image asset is needed.
struct GoogleMark: View {
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, lw = w * 0.2, r = (w - lw) / 2
            let c = CGPoint(x: w / 2, y: w / 2)
            func arc(_ from: Double, _ to: Double, _ color: Color) {
                var p = Path()
                p.addArc(center: c, radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
                ctx.stroke(p, with: .color(color), lineWidth: lw)
            }
            arc(-40, 45, Color(hex: 0x4285F4))   // blue, right
            arc(45, 135, Color(hex: 0x34A853))   // green, bottom
            arc(135, 215, Color(hex: 0xFBBC05))  // yellow, left
            arc(215, 320, Color(hex: 0xEA4335))  // red, top
            ctx.fill(Path(CGRect(x: w / 2, y: w / 2 - lw / 2, width: w / 2 - lw / 2 + lw / 2, height: lw)),
                     with: .color(Color(hex: 0x4285F4)))
        }
        .accessibilityHidden(true)
    }
}

/// The yellow app icon mark (plane on its dotted path), drawn in SwiftUI.
struct AppMark: View {
    var size: CGFloat = 40

    var body: some View {
        Canvas { ctx, s in
            let k = s.width / 100
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 23 * k, style: .continuous), with: .color(Palette.accent))
            var trail = Path()
            trail.move(to: CGPoint(x: 10 * k, y: 90 * k))
            trail.addCurve(to: CGPoint(x: 32 * k, y: 67 * k), control1: CGPoint(x: 13 * k, y: 81 * k), control2: CGPoint(x: 19 * k, y: 72 * k))
            ctx.stroke(trail, with: .color(Color(hex: 0x0C090C)),
                       style: StrokeStyle(lineWidth: 5.5 * k, lineCap: .round, dash: [0.1 * k, 10 * k]))
            var plane = ctx
            plane.translateBy(x: 61 * k, y: 39 * k)
            plane.rotate(by: .degrees(45))
            plane.scaleBy(x: 3.8 * k, y: 3.8 * k)
            plane.translateBy(x: -12, y: -12)
            plane.fill(PlaneGlyph.path, with: .color(Color(hex: 0x0C090C)))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The plane glyph from the design's icon (24×24 units, nose up).
enum PlaneGlyph {
    static let path: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 12, y: 2))
        p.addCurve(to: CGPoint(x: 13.4, y: 4), control1: CGPoint(x: 12.8, y: 2), control2: CGPoint(x: 13.4, y: 2.9))
        p.addLine(to: CGPoint(x: 13.4, y: 9.2))
        p.addLine(to: CGPoint(x: 21, y: 13.6))
        p.addLine(to: CGPoint(x: 21, y: 15.6))
        p.addLine(to: CGPoint(x: 13.4, y: 13.4))
        p.addLine(to: CGPoint(x: 13.4, y: 18))
        p.addLine(to: CGPoint(x: 15.6, y: 19.6))
        p.addLine(to: CGPoint(x: 15.6, y: 21))
        p.addLine(to: CGPoint(x: 12, y: 20))
        p.addLine(to: CGPoint(x: 8.4, y: 21))
        p.addLine(to: CGPoint(x: 8.4, y: 19.6))
        p.addLine(to: CGPoint(x: 10.6, y: 18))
        p.addLine(to: CGPoint(x: 10.6, y: 13.4))
        p.addLine(to: CGPoint(x: 3, y: 15.6))
        p.addLine(to: CGPoint(x: 3, y: 13.6))
        p.addLine(to: CGPoint(x: 10.6, y: 9.2))
        p.addLine(to: CGPoint(x: 10.6, y: 4))
        p.addCurve(to: CGPoint(x: 12, y: 2), control1: CGPoint(x: 10.6, y: 2.9), control2: CGPoint(x: 11.2, y: 2))
        p.closeSubpath()
        return p
    }()
}

#Preview {
    SignInView().environment(Session())
}
