import SwiftUI

/// Airport-board split-flap tiles for codes and times ("MNL", "08:40"), after `.sf` in the design.
/// Dark tiles in light mode, light tiles in dark mode; `inverted` forces light tiles (`.sf.inv`,
/// used on the dark hero). Spaces and colons sit between tiles without a tile of their own.
/// Characters flip when the text changes.
struct SplitFlap: View {
    enum Size {
        /// 14×24, 18pt (inline times).
        case small
        /// 28×42, 34pt (live panel codes).
        case medium
        /// 34×52, 40pt (flight number entry).
        case large

        var tile: CGSize {
            switch self {
            case .small: CGSize(width: 14, height: 24)
            case .medium: CGSize(width: 28, height: 42)
            case .large: CGSize(width: 34, height: 52)
            }
        }
        var font: CGFloat {
            switch self { case .small: 18; case .medium: 34; case .large: 40 }
        }
        var radius: CGFloat { self == .small ? 3 : 5 }
        var gap: CGFloat { self == .small ? 2 : 3 }
    }

    let text: String
    var size: Size = .small
    var inverted = false

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = inverted || scheme == .dark
        HStack(spacing: size.gap) {
            ForEach(Array(text.enumerated()), id: \.offset) { i, ch in
                switch ch {
                case " ":
                    Color.clear.frame(width: size.tile.width * 0.3, height: size.tile.height)
                case ":":
                    Text(":")
                        .font(.barlow(size.font, bold: false))
                        .foregroundStyle(inverted ? Color.white : Palette.ink)
                        .frame(width: size.tile.width * 0.43)
                default:
                    FlapTile(character: ch, size: size, light: light, delay: Double(i) * 0.07)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

private struct FlapTile: View {
    let character: Character
    let size: SplitFlap.Size
    let light: Bool
    let delay: Double

    @State private var shown: Character = " "
    @State private var flip = 0.0

    var body: some View {
        let top = light ? Color(hex: 0xF6F3F7) : Color(hex: 0x2E2530)
        let bottom = light ? Color(hex: 0xE4DEE5) : Color(hex: 0x1D161E)
        let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        ZStack {
            VStack(spacing: 0) { top; bottom }
            Text(String(shown))
                .font(.barlow(size.font, bold: false))
                .foregroundStyle(light ? Color(hex: 0x0C090C) : Color(hex: 0xFAF8FA))
            // Hinge line across the middle.
            Rectangle()
                .fill(light ? Color(hex: 0x0C090C, opacity: 0.22) : Color.black.opacity(0.6))
                .frame(height: 1)
        }
        .frame(width: size.tile.width, height: size.tile.height)
        .clipShape(shape)
        .shadow(color: .black.opacity(light ? 0.4 : 0.25), radius: 0.5, y: 1)
        .rotation3DEffect(.degrees(flip), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.5)
        .onAppear { shown = character }
        .onChange(of: character) { _, new in
            withAnimation(.easeIn(duration: 0.12).delay(delay)) { flip = -90 } completion: {
                shown = new
                flip = 90
                withAnimation(.easeOut(duration: 0.14)) { flip = 0 }
            }
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        SplitFlap(text: "5J 5054", size: .large)
        SplitFlap(text: "MNL", size: .medium)
        SplitFlap(text: "08:40")
        SplitFlap(text: "06", inverted: true)
            .padding().background(Palette.hero)
    }
    .padding()
}
