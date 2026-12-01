import SwiftUI
import UIKit
import CoreText

// Kuarta-style design tokens from the Flightmates design canvas.
// Light and dark values match the `.th` / `.th.dk` CSS variables in the mockups.
enum Palette {
    static let bg = dynamic(light: 0xF3F1F3, dark: 0x0F0B10)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1C171D)
    static let ink = dynamic(light: 0x0C090C, dark: 0xF3EFF4)
    /// Text on an ink-colored fill (selected chips, primary button).
    static let onInk = dynamic(light: 0xFFFFFF, dark: 0x0C090C)
    static let muted = dynamic(light: 0x79697B, dark: 0xA89BAA)
    static let chip = dynamic(light: 0xE7E4E7, dark: 0x2A232B)
    static let line = dynamic(light: 0xD7D0D7, dark: 0x332B34)
    static let warnFg = dynamic(light: 0x7A4B00, dark: 0xFFC970)
    static let ok = Color(hex: 0x2E9E5B)
    /// Dark hero used at the top of Flights (same in both modes).
    static let hero = Color(hex: 0x1D161E)
    static let mauve = Color(hex: 0x6B5B6E)
    static let plum = Color(hex: 0x3A2F3C)
    /// Secondary text on the dark hero.
    static let heroMuted = Color(hex: 0xCFC4D1)
    /// Brand accent (Cebu Pacific-ish yellow).
    static let accent = Color(hex: 0xFFC72C)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

/// The hero background from the design: #1D161E with a mauve glow top right and plum bottom left.
struct HeroBackground: View {
    var body: some View {
        ZStack {
            Palette.hero
            RadialGradient(colors: [Palette.mauve, Palette.mauve.opacity(0)], center: UnitPoint(x: 0.92, y: -0.06), startRadius: 0, endRadius: 300)
            RadialGradient(colors: [Palette.plum, Palette.plum.opacity(0)], center: UnitPoint(x: 0, y: 1.1), startRadius: 0, endRadius: 260)
        }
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
    /// Titles and headlines (bold) and numbers (semibold): Barlow Condensed.
    /// Pair titles with `.textCase(.uppercase)`.
    static func barlow(_ size: CGFloat, bold: Bool = true) -> Font {
        .custom(bold ? "BarlowCondensed-Bold" : "BarlowCondensed-SemiBold", size: size).monospacedDigit()
    }
}

extension View {
    /// Screen titles and headlines: Barlow Condensed Bold 32, uppercase.
    func titleStyle(_ size: CGFloat = 32) -> some View {
        font(.barlow(size)).textCase(.uppercase).foregroundStyle(Palette.ink)
    }

    /// Section labels: Barlow Condensed 13, uppercase, tracked.
    func sectionLabel() -> some View {
        font(.barlow(13, bold: false)).textCase(.uppercase).tracking(1.6).foregroundStyle(Palette.muted)
    }
}

// MARK: - Components

/// The design's `.btn`: ink fill, 18pt corners, 56 tall, uppercase tracked label.
struct PrimaryButtonStyle: ButtonStyle {
    var background: Color = Palette.ink
    var foreground: Color = Palette.onInk
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.outfit(13, .semibold)).tracking(2).textCase(.uppercase)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
    }
}

/// Older full-width capsule button, still used on the welcome screen.
struct PillButtonStyle: ButtonStyle {
    var background: Color = Palette.ink
    var foreground: Color = Palette.onInk
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.outfit(16, .semibold))
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
    }
}

/// The design's `.chip`: 36 tall capsule, ink fill when selected.
struct ChipStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.outfit(14, .medium))
            .padding(.horizontal, 13)
            .frame(height: 36)
            .foregroundStyle(selected ? Palette.onInk : Palette.ink)
            .background(selected ? Palette.ink : Palette.chip, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// 44pt round icon button on a chip fill (`.ib`).
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 44, height: 44)
            .foregroundStyle(Palette.ink)
            .background(Palette.chip, in: Circle())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// White card with 18pt corners and the design's soft shadow (`.card`), padded.
struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground(radius: radius)
    }
}

extension View {
    func card(padding: CGFloat = 16, radius: CGFloat = 18) -> some View {
        modifier(CardModifier(padding: padding, radius: radius))
    }

    /// The card fill and shadow without padding, for grouped lists.
    func cardBackground(radius: CGFloat = 18) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Palette.card)
                .shadow(color: Color(hex: 0x0C090C, opacity: 0.04), radius: 1, y: 1)
                .shadow(color: Color(hex: 0x0C090C, opacity: 0.05), radius: 9, y: 6)
        )
    }

    /// Floating Liquid Glass controls (header buttons, chips over the map).
    func liquidGlass<S: Shape>(in shape: S) -> some View {
        glassEffect(.regular, in: shape)
    }
}

/// Section header: uppercase label on the left, small muted note on the right.
struct SectionHeader: View {
    let title: String
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).sectionLabel()
            Spacer()
            if let note { Text(note).font(.outfit(13)).foregroundStyle(Palette.muted) }
        }
        .padding(.horizontal, 4)
    }
}

/// Rows in one card, separated by 1pt lines in the background color (`.row + .row`).
struct GroupedCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(Palette.bg).frame(height: 1) }
                    row
                }
            }
        }
        .cardBackground()
    }
}

/// 4pt progress bar.
struct ProgressBar: View {
    let value: Double
    var track: Color = Palette.chip
    var fill: Color = Palette.ink

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(fill).frame(width: g.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityLabel("\(Int(value * 100)) percent flown")
    }
}


// MARK: - Motion

/// Fades and lifts a view in when it first appears, staggered by `order`.
struct AppearIn: ViewModifier {
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .onAppear {
                withAnimation(.spring(duration: 0.5, bounce: 0.2).delay(Double(order) * 0.05)) { shown = true }
            }
    }
}

extension View {
    func appearIn(order: Int) -> some View { modifier(AppearIn(order: order)) }
}
