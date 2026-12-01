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
    /// Estimated times: same tiles, dimmed digits (`.sf.est`).
    var muted = false
    /// Typing: one quick flip per change, no riffle and no stagger.
    var quick = false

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
                    FlapTile(character: ch, size: size, light: light, muted: muted, quick: quick,
                             delay: quick ? 0 : Double(min(i, 5)) * 0.035)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// One split-flap tile, built like the real thing: a fixed top and bottom half plus two
/// moving flaps hinged at the middle. Changing character drops the old top flap and swings
/// the new bottom flap down. On first appear (and on change) it riffles through a few
/// characters before landing, staggered across the tiles like a departures board.
private struct FlapTile: View {
    let character: Character
    let size: SplitFlap.Size
    let light: Bool
    var muted = false
    var quick = false
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var current: Character = " "
    @State private var previous: Character = " "
    /// Falling top flap (shows `previous`): 0 → -90.
    @State private var topAngle = -90.0
    /// Rising bottom flap (shows `current`): 90 → 0.
    @State private var bottomAngle = 0.0
    @State private var job: Task<Void, Never>?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        ZStack {
            half(current, top: true)
            half(previous, top: false)
            half(previous, top: true)
                .rotation3DEffect(.degrees(topAngle), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.45)
            half(current, top: false)
                .rotation3DEffect(.degrees(bottomAngle), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.45)
            // Hinge line across the middle.
            Rectangle()
                .fill(light ? Color(hex: 0x0C090C, opacity: 0.22) : Color.black.opacity(0.6))
                .frame(height: 1)
        }
        .frame(width: size.tile.width, height: size.tile.height)
        .clipShape(shape)
        .shadow(color: .black.opacity(light ? 0.4 : 0.25), radius: 0.5, y: 1)
        .onAppear { run(to: character, riffle: quick ? 0 : 3) }
        .onChange(of: character) { _, new in run(to: new, riffle: quick ? 0 : 1) }
        .onDisappear { job?.cancel() }
    }

    /// The top or bottom half of a tile showing `ch`, full size with the other half masked,
    /// so both flaps hinge on the tile's centre line.
    private func half(_ ch: Character, top: Bool) -> some View {
        let w = size.tile.width, h = size.tile.height
        return ZStack {
            VStack(spacing: 0) {
                light ? Color(hex: 0xF6F3F7) : Color(hex: 0x2E2530)
                light ? Color(hex: 0xE4DEE5) : Color(hex: 0x1D161E)
            }
            Text(String(ch))
                .font(.barlow(size.font, bold: false))
                .foregroundStyle(muted ? (light ? Color(hex: 0x79697B) : Color(hex: 0xA89BAA))
                                 : (light ? Color(hex: 0x0C090C) : Color(hex: 0xFAF8FA)))
        }
        .frame(width: w, height: h)
        .mask(alignment: top ? .top : .bottom) { Rectangle().frame(width: w, height: h / 2) }
    }

    private func run(to target: Character, riffle: Int) {
        job?.cancel()
        if reduceMotion {
            previous = target; current = target; topAngle = -90; bottomAngle = 0
            return
        }
        guard target != current else { return }
        let steps = Self.riffle(toward: target, count: riffle) + [target]
        job = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            for ch in steps {
                if Task.isCancelled { return }
                await flip(to: ch)
            }
        }
    }

    private func flip(to ch: Character) async {
        let fall = 0.05, rise = 0.065
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            previous = current
            current = ch
            topAngle = 0
            bottomAngle = 90
        }
        // Let that frame land before animating, or SwiftUI merges the two changes.
        try? await Task.sleep(for: .milliseconds(16))
        withAnimation(.easeIn(duration: fall)) { topAngle = -90 }
        try? await Task.sleep(for: .seconds(fall))
        withAnimation(.easeOut(duration: rise)) { bottomAngle = 0 }
        try? await Task.sleep(for: .seconds(rise))
    }

    /// A few random characters of the same kind as the target (digits for digits).
    private static func riffle(toward target: Character, count: Int) -> [Character] {
        let pool: [Character]
        if target.isNumber { pool = Array("0123456789") }
        else if target.isLetter { pool = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ") }
        else { return [] }
        return (0..<count).map { _ in pool.randomElement() ?? target }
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
