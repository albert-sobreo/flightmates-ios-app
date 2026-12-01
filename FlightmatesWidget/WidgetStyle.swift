import SwiftUI
import CoreText

/// Colors and type for the widget extension, copied from the app's Theme (the extension
/// can't see the app's code).
enum WidgetPalette {
    static let accent = Color(red: 1, green: 199 / 255, blue: 44 / 255)        // #FFC72C
    static let hero = Color(red: 29 / 255, green: 22 / 255, blue: 30 / 255)    // #1D161E
    static let mauve = Color(red: 107 / 255, green: 91 / 255, blue: 110 / 255) // #6B5B6E
    static let muted = Color(red: 207 / 255, green: 196 / 255, blue: 209 / 255) // #CFC4D1
    static let tile = Color(red: 58 / 255, green: 47 / 255, blue: 60 / 255)    // #3A2F3C
    static let ink = Color(red: 12 / 255, green: 9 / 255, blue: 12 / 255)      // #0C090C
}

enum WidgetFonts {
    /// The fonts ship inside the extension too; register them once.
    nonisolated static let register: Void = {
        for name in ["Outfit-Variable", "BarlowCondensed-Bold", "BarlowCondensed-SemiBold"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()
}

extension Font {
    static func outfit(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Outfit", size: size).weight(weight)
    }
    static func barlow(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "BarlowCondensed-Bold" : "BarlowCondensed-SemiBold", size: size).monospacedDigit()
    }
}

/// The plane from the app icon (24×24 artwork, nose up). Rotate it to point where it flies.
struct PlaneShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * s, oy = rect.midY - 12 * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var path = Path()
        path.move(to: p(12, 2))
        path.addCurve(to: p(13.4, 4), control1: p(12.8, 2), control2: p(13.4, 2.9))
        path.addLine(to: p(13.4, 9.2))
        path.addLine(to: p(21, 13.6))
        path.addLine(to: p(21, 15.6))
        path.addLine(to: p(13.4, 13.4))
        path.addLine(to: p(13.4, 18))
        path.addLine(to: p(15.6, 19.6))
        path.addLine(to: p(15.6, 21))
        path.addLine(to: p(12, 20))
        path.addLine(to: p(8.4, 21))
        path.addLine(to: p(8.4, 19.6))
        path.addLine(to: p(10.6, 18))
        path.addLine(to: p(10.6, 13.4))
        path.addLine(to: p(3, 15.6))
        path.addLine(to: p(3, 13.6))
        path.addLine(to: p(10.6, 9.2))
        path.addLine(to: p(10.6, 4))
        path.addCurve(to: p(12, 2), control1: p(10.6, 2.9), control2: p(11.2, 2))
        path.closeSubpath()
        return path
    }
}

struct PlaneIcon: View {
    var size: CGFloat = 16
    var angle: Double = 45
    var color: Color = WidgetPalette.accent

    var body: some View {
        PlaneShape().fill(color).frame(width: size, height: size).rotationEffect(.degrees(angle))
    }
}

/// Yellow square with the airline's two-letter code.
struct AirlineBadge: View {
    let code: String
    var size: CGFloat = 30

    var body: some View {
        Text(code)
            .font(.outfit(size * 0.37, .bold))
            .foregroundStyle(WidgetPalette.ink)
            .frame(width: size, height: size)
            .background(WidgetPalette.accent, in: RoundedRectangle(cornerRadius: size / 3, style: .continuous))
    }
}

/// A countdown that the system ticks on its own ("2:51:03"). A range that already ended
/// shows 0:00.
struct CountdownText: View {
    let to: Date

    var body: some View {
        let now = Date.now
        Text(timerInterval: now...max(to, now), countsDown: true)
            .monospacedDigit()
    }
}

/// Flown share of the route, filled by the system between updates.
struct RouteProgress: View {
    let start: Date
    let end: Date
    var done = false

    var body: some View {
        Group {
            if done || end <= start {
                ProgressView(value: done ? 1 : 0)
            } else {
                ProgressView(timerInterval: start...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            }
        }
        .progressViewStyle(.linear)
        .tint(WidgetPalette.accent)
        .labelsHidden()
    }
}
