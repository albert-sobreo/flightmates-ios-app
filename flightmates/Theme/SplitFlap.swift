import SwiftUI

/// Airport-board split-flap tiles for codes and times ("MNL", "08:40").
/// Dark tiles with light characters; inverted (light tiles, dark characters) in dark mode,
/// matching the design. Characters flip when the text changes.
struct SplitFlap: View {
    enum Size {
        case small, medium, large
        var tile: CGSize {
            switch self {
            case .small: CGSize(width: 18, height: 26)
            case .medium: CGSize(width: 26, height: 36)
            case .large: CGSize(width: 36, height: 50)
            }
        }
        var font: CGFloat {
            switch self { case .small: 17; case .medium: 24; case .large: 34 }
        }
    }

    let text: String
    var size: Size = .medium
    /// Force light tiles (e.g. on the dark hero card).
    var inverted = false

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = inverted != (scheme == .dark)
        HStack(spacing: 2) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                FlapTile(character: ch, size: size, light: light)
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

    @State private var shown: Character = " "
    @State private var flip = 0.0

    var body: some View {
        let tileColor = light ? Color(hex: 0xF3F1F3) : Color(hex: 0x1D161E)
        let textColor = light ? Color(hex: 0x0C090C) : Color.white
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tileColor)
            Text(String(shown))
                .font(.barlow(size.font))
                .foregroundStyle(textColor)
                .contentTransition(.numericText())
            // Hinge line across the middle.
            Rectangle()
                .fill(Color.black.opacity(light ? 0.12 : 0.45))
                .frame(height: 1)
        }
        .frame(width: size.tile.width, height: size.tile.height)
        .rotation3DEffect(.degrees(flip), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.6)
        .onAppear { shown = character }
        .onChange(of: character) { _, new in
            withAnimation(.easeIn(duration: 0.12)) { flip = -90 } completion: {
                shown = new
                flip = 90
                withAnimation(.easeOut(duration: 0.12)) { flip = 0 }
            }
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        SplitFlap(text: "MNL", size: .large)
        SplitFlap(text: "08:40")
        SplitFlap(text: "NRT", size: .small, inverted: true)
            .padding().background(Palette.hero)
    }
    .padding()
}
