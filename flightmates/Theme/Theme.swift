import SwiftUI
import UIKit
import CoreText

// Kuarta-style design tokens from the Flightmates design canvas.
// Light and dark values match the `.th` / `.th.dk` CSS variables in the mockups.
enum Palette {
    static let bg = dynamic(light: 0xF3F1F3, dark: 0x0F0B10)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1D161E)
    static let ink = dynamic(light: 0x0C090C, dark: 0xF3F1F3)
    static let muted = dynamic(light: 0x79697B, dark: 0xA595A7)
    static let chip = dynamic(light: 0xE7E4E7, dark: 0x2A222B)
    static let line = dynamic(light: 0xE7E4E7, dark: 0x2E2530)
    /// Dark hero card used at the top of Flights (same in both modes).
    static let hero = Color(hex: 0x1D161E)
    static let mauve = Color(hex: 0x6B5B6E)
    /// Brand accent (Cebu Pacific-ish yellow).
    static let accent = Color(hex: 0xFFC72C)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// "#RRGGBB" from the airlines table.
    init?(hexString: String?) {
        guard let s = hexString?.trimmingCharacters(in: CharacterSet(charactersIn: "#")),
              s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(hex: v)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

// MARK: - Type

enum Typeface {
    /// Registers the bundled fonts once at launch (no Info.plist entry needed).
    static func registerBundledFonts() {
        for name in ["Outfit-Variable", "BarlowCondensed-Bold", "BarlowCondensed-SemiBold"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

extension Font {
    /// Body text: Outfit.
    static func outfit(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Outfit", size: size).weight(weight)
    }
    /// Titles, headlines and numbers: Barlow Condensed. Pair titles with `.textCase(.uppercase)`.
    static func barlow(_ size: CGFloat, bold: Bool = true) -> Font {
        .custom(bold ? "BarlowCondensed-Bold" : "BarlowCondensed-SemiBold", size: size)
    }
}

extension View {
    /// Screen titles and headlines: Barlow Condensed Bold, uppercase.
    func titleStyle(_ size: CGFloat = 34) -> some View {
        font(.barlow(size)).textCase(.uppercase).foregroundStyle(Palette.ink)
    }

    /// Section labels: Barlow Condensed 13, uppercase, tracked.
    func sectionLabel() -> some View {
        font(.barlow(13, bold: false)).textCase(.uppercase).tracking(1.4).foregroundStyle(Palette.muted)
    }
}

// MARK: - Components

/// The black pill call-to-action at the bottom of screens.
struct PillButtonStyle: ButtonStyle {
    var background: Color = Palette.ink
    var foreground: Color = Palette.bg

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.outfit(16, .semibold))
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// White card with 18pt corners.
struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }

    /// Floating Liquid Glass controls (header buttons, chips over the map).
    func liquidGlass<S: Shape>(in shape: S) -> some View {
        glassEffect(.regular, in: shape)
    }
}
