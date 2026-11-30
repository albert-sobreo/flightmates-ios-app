import SwiftUI
import CoreLocation

/// The cruise hero from the design: a dark dotted globe (land as dots, brighter toward the
/// centre), the great-circle route dashed ahead and glowing yellow behind the plane, and the
/// two airports labelled. The view of the globe is chosen so the route sits in the upper half,
/// above the info panel.
struct DottedGlobe: View {
    let origin: CLLocationCoordinate2D
    let originCode: String
    let dest: CLLocationCoordinate2D
    let destCode: String
    /// Flown track (observed and predicted points), oldest first. May be empty.
    let track: [CLLocationCoordinate2D]
    /// Where to draw the plane.
    let plane: CLLocationCoordinate2D
    var accent: Color = Palette.accent

    var body: some View {
        GeometryReader { geo in
            let g = GlobeProjection(size: geo.size, from: origin, to: dest)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in var c = ctx; draw(&c, g) }
                if let p = g.project(plane) {
                    Halo(color: accent).position(p)
                }
                label(originCode, at: g.project(origin))
                label(destCode, at: g.project(dest))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Globe showing the flight from \(originCode) to \(destCode)")
    }

    @ViewBuilder
    private func label(_ code: String, at p: CGPoint?) -> some View {
        if let p {
            Text(code)
                .font(.outfit(12, .semibold)).tracking(1.4)
                .foregroundStyle(.white)
                .position(x: p.x + 14, y: p.y + 14)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ g: GlobeProjection) {
        // Atmosphere and disc.
        let disc = CGRect(x: g.center.x - g.radius, y: g.center.y - g.radius, width: g.radius * 2, height: g.radius * 2)
        let glow = disc.insetBy(dx: -g.radius * 0.05, dy: -g.radius * 0.05)
        ctx.fill(Path(ellipseIn: glow), with: .radialGradient(
            Gradient(stops: [.init(color: Color(hex: 0xA89BAA, opacity: 0), location: 0.93),
                             .init(color: Color(hex: 0xA89BAA, opacity: 0.16), location: 0.98),
                             .init(color: Color(hex: 0xA89BAA, opacity: 0), location: 1)]),
            center: g.center, startRadius: 0, endRadius: glow.width / 2))
        ctx.fill(Path(ellipseIn: disc), with: .radialGradient(
            Gradient(colors: [Color(hex: 0x2E2530), Color(hex: 0x1D161E)]),
            center: CGPoint(x: disc.minX + disc.width * 0.45, y: disc.minY + disc.height * 0.25),
            startRadius: 0, endRadius: g.radius * 1.5))
        ctx.stroke(Path(ellipseIn: disc), with: .color(Color(hex: 0x4A3E4C)), lineWidth: 1)

        // Land dots in three brightness bands (dimmer toward the limb).
        var bands = [Path(), Path(), Path()]
        let dot: CGFloat = max(2.2, min(3.2, g.radius / 140))
        let bounds = CGRect(origin: .zero, size: g.size).insetBy(dx: -4, dy: -4)
        for d in LandMask.dots {
            let (p, c) = g.projectWithDepth(lat: d.lat, lon: d.lon)
            guard c > 0.05, bounds.contains(p) else { continue }
            let band = c > 0.6 ? 2 : (c > 0.3 ? 1 : 0)
            bands[band].addEllipse(in: CGRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot))
        }
        for (i, opacity) in [0.22, 0.42, 0.62].enumerated() {
            ctx.fill(bands[i], with: .color(Color(hex: 0xD9CFDB, opacity: opacity)))
        }

        // Route: dashed ahead of the plane, glowing behind it.
        let planeAt = GreatCircle.fraction(of: plane, from: origin, to: dest)
        let ahead = g.path(GreatCircle.points(from: plane, to: dest, steps: 48))
        ctx.stroke(ahead, with: .color(.white.opacity(0.38)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2, 5]))

        let flownCoords = track.count > 1 ? track + [plane] : GreatCircle.points(from: origin, to: plane, steps: max(2, Int(48 * planeAt)))
        let flown = g.path(flownCoords)
        ctx.stroke(flown, with: .color(accent.opacity(0.25)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        ctx.stroke(flown, with: .color(accent), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))

        for (coord, opacity) in [(origin, 1.0), (dest, 0.7)] {
            guard let p = g.project(coord) else { continue }
            let r = CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: r), with: .color(Palette.hero))
            ctx.stroke(Path(ellipseIn: r), with: .color(.white.opacity(opacity)), lineWidth: 2)
        }

        // Plane, pointing along the route on screen.
        guard let p = g.project(plane) else { return }
        let next = GreatCircle.interpolate(from: plane, to: dest, fraction: 0.02)
        let q = g.project(next) ?? CGPoint(x: p.x + 1, y: p.y - 1)
        var pc = ctx
        pc.translateBy(x: p.x, y: p.y)
        pc.rotate(by: .radians(atan2(q.y - p.y, q.x - p.x) + .pi / 2))
        pc.translateBy(x: -12, y: -12)
        pc.fill(PlaneGlyph.path, with: .color(accent))
        pc.stroke(PlaneGlyph.path, with: .color(Palette.hero), lineWidth: 1)
    }
}

/// Pulsing ring around the plane.
private struct Halo: View {
    let color: Color
    @State private var go = false

    var body: some View {
        Circle()
            .stroke(color, lineWidth: 1.5)
            .frame(width: 14, height: 14)
            .scaleEffect(go ? 3.1 : 1)
            .opacity(go ? 0 : 0.55)
            .onAppear { withAnimation(.easeOut(duration: 2.2).repeatForever(autoreverses: false)) { go = true } }
            .allowsHitTesting(false)
    }
}

/// Orthographic projection framed on a route.
struct GlobeProjection {
    let size: CGSize
    let center: CGPoint
    let radius: CGFloat
    private let lat0: Double, lon0: Double

    init(size: CGSize, from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) {
        self.size = size
        let mid = GreatCircle.interpolate(from: a, to: b, fraction: 0.5)
        let span = max(GreatCircle.angle(a, b), 0.05)
        // Route about 60% of the width; the globe never smaller than the screen width.
        let r = min(max(size.width * 0.3 / sin(span / 2), size.width * 0.95), size.width * 4)
        radius = r
        // Tilt the view south so the route sits ~45% up the screen, above the panel.
        let lift = asin(min(0.9, (size.height * 0.6 - size.height * 0.36) / r)) * 180 / .pi
        lat0 = mid.latitude - lift
        lon0 = mid.longitude
        center = CGPoint(x: size.width / 2, y: size.height * 0.6)
    }

    func projectWithDepth(lat: Double, lon: Double) -> (CGPoint, Double) {
        let la = lat * .pi / 180, l0 = lat0 * .pi / 180
        let dl = (lon - lon0) * .pi / 180
        let cosc = sin(l0) * sin(la) + cos(l0) * cos(la) * cos(dl)
        let x = cos(la) * sin(dl)
        let y = cos(l0) * sin(la) - sin(l0) * cos(la) * cos(dl)
        return (CGPoint(x: center.x + radius * x, y: center.y - radius * y), cosc)
    }

    func project(_ c: CLLocationCoordinate2D) -> CGPoint? {
        let (p, depth) = projectWithDepth(lat: c.latitude, lon: c.longitude)
        guard depth > 0 else { return nil }
        return p
    }

    func path(_ coords: [CLLocationCoordinate2D]) -> Path {
        var path = Path()
        var started = false
        for c in coords {
            guard let p = project(c) else { started = false; continue }
            if started { path.addLine(to: p) } else { path.move(to: p); started = true }
        }
        return path
    }
}

/// Great-circle helpers on the unit sphere.
enum GreatCircle {
    private static func vec(_ c: CLLocationCoordinate2D) -> SIMD3<Double> {
        let la = c.latitude * .pi / 180, lo = c.longitude * .pi / 180
        return SIMD3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
    }

    private static func coord(_ v: SIMD3<Double>) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: atan2(v.z, (v.x * v.x + v.y * v.y).squareRoot()) * 180 / .pi,
                               longitude: atan2(v.y, v.x) * 180 / .pi)
    }

    /// Central angle in radians.
    static func angle(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let d = min(max((vec(a) * vec(b)).sum(), -1), 1)
        return acos(d)
    }

    static func interpolate(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D, fraction t: Double) -> CLLocationCoordinate2D {
        let w = angle(a, b)
        guard w > 1e-6 else { return a }
        let va = vec(a), vb = vec(b)
        let v = va * (sin((1 - t) * w) / sin(w)) + vb * (sin(t * w) / sin(w))
        return coord(v)
    }

    static func points(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D, steps: Int) -> [CLLocationCoordinate2D] {
        (0...max(steps, 1)).map { interpolate(from: a, to: b, fraction: Double($0) / Double(max(steps, 1))) }
    }

    /// How far along a→b the point p is, 0...1 (by distance from a).
    static func fraction(of p: CLLocationCoordinate2D, from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let total = angle(a, b)
        guard total > 1e-6 else { return 1 }
        return min(max(angle(a, p) / total, 0), 1)
    }
}
