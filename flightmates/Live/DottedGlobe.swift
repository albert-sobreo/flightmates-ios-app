import SwiftUI
import SceneKit
import CoreLocation
import simd
import Observation

// Cruise hero: a 3D dotted globe rendered with SceneKit, after the approach of
// inventhq/dot-globe (MIT, © 2023 Invent): a dark earth sphere covered in land dots
// spread evenly on a Fibonacci sphere, with a soft rim glow. On top of that it draws the
// great-circle route (glowing yellow behind the plane, dashed ahead), the airports, and the
// plane with a pulsing halo. The globe is turned so the route sits in the upper half of the
// screen, above the info panel.
struct DottedGlobe: View {
    let origin: CLLocationCoordinate2D
    let originCode: String
    let dest: CLLocationCoordinate2D
    let destCode: String
    /// Flown track (observed and predicted points), oldest first. May be empty.
    let track: [CLLocationCoordinate2D]
    let plane: CLLocationCoordinate2D
    /// Zoom and spin, driven by the screen's gestures.
    let control: GlobeControl
    var accent: Color = Palette.accent

    var body: some View {
        GeometryReader { geo in
            let base = GlobeConfig(
                size: geo.size,
                origin: LatLon(origin), originCode: originCode,
                dest: LatLon(dest), destCode: destCode,
                track: track.map(LatLon.init), plane: LatLon(plane),
                accent: UIColor(accent), zoom: 1, panLat: 0, panLon: 0)
            let z = GlobeSceneBuilder.clampZoom(control.zoom, base)
            // The dots are laid out per zoom level (powers of two), so most pinches only move
            // the camera and the dots never jump.
            let level = pow(2, log2(z).rounded())
            // Pinch and drag in progress don't come through here: the control hands them
            // straight to the scene, so spinning never re-runs this body.
            GlobeSceneView(config: base.with(zoom: level, panLat: control.panLat, panLon: control.panLon),
                           control: control)
                .onChange(of: control.zoom) { if control.zoom != z { control.zoom = z } }
        }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Globe showing the flight from \(originCode) to \(destCode)")
    }
}

/// Gesture state for the globe: committed zoom and spin, plus the live pinch and drag.
/// The screen owns it and feeds it from its gestures; the globe reads it.
@Observable final class GlobeControl {
    var zoom = 1.0
    /// Spin away from the default framing, in degrees of latitude and longitude.
    var panLat = 0.0
    var panLon = 0.0
    /// Live pinch and drag. Not observed: every change goes straight to the scene through
    /// `live`, skipping SwiftUI, which keeps spinning smooth.
    @ObservationIgnored var pinch: CGFloat = 1 { didSet { live?() } }
    @ObservationIgnored var drag: CGSize = .zero { didSet { live?() } }
    /// Set by the globe: moves the camera and turns the globe for the current values.
    @ObservationIgnored var live: (() -> Void)?
    /// Globe radius in points as last drawn, and the default centre latitude; set by the globe.
    @ObservationIgnored var radiusPts = 0.0
    @ObservationIgnored var baseLat = 0.0

    var isDefault: Bool { zoom == 1 && panLat == 0 && panLon == 0 }

    /// Degrees to spin for a drag of `t` points: the surface follows the finger.
    func spin(for t: CGSize) -> (lat: Double, lon: Double) {
        guard radiusPts > 0 else { return (0, 0) }
        return (Double(t.height) / radiusPts * 180 / .pi, -Double(t.width) / radiusPts * 180 / .pi)
    }

    func endPinch(_ m: CGFloat) { zoom *= Double(m); pinch = 1 }

    func endDrag(_ t: CGSize) {
        let d = spin(for: t)
        panLat = min(max(panLat + d.lat, -80 - baseLat), 80 - baseLat)
        panLon = (panLon + d.lon).truncatingRemainder(dividingBy: 360)
        drag = .zero
    }

    func reset() { zoom = 1; pinch = 1; panLat = 0; panLon = 0; drag = .zero }
}

struct LatLon: Equatable {
    let lat: Double, lon: Double
    init(_ c: CLLocationCoordinate2D) { lat = c.latitude; lon = c.longitude }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

struct GlobeConfig: Equatable {
    let size: CGSize
    let origin: LatLon, originCode: String
    let dest: LatLon, destCode: String
    let track: [LatLon]
    let plane: LatLon
    let accent: UIColor
    let zoom: Double
    let panLat: Double, panLon: Double

    func with(zoom: Double, panLat: Double, panLon: Double) -> GlobeConfig {
        GlobeConfig(size: size, origin: origin, originCode: originCode, dest: dest, destCode: destCode,
                    track: track, plane: plane, accent: accent, zoom: zoom, panLat: panLat, panLon: panLon)
    }
}

/// One SceneKit scene for the life of the view. A pinch or drag moves the camera and turns
/// the globe live; when the gesture ends the globe's contents are rebuilt for the new view
/// (so the dots stay evenly spaced) and swapped in place in a single transaction, with the
/// camera already matching, so nothing flickers.
private struct GlobeSceneView: UIViewRepresentable {
    let config: GlobeConfig
    let control: GlobeControl

    final class Coordinator {
        let scene = SCNScene()
        let camera = SCNCamera()
        let cameraNode = SCNNode()
        var built: GlobeConfig?
        var builder: GlobeSceneBuilder?
        var globe: SCNNode?
        weak var control: GlobeControl?
        /// The pan the current dots were culled for (dots outside the screen are skipped).
        var dotsPan: (lat: Double, lon: Double) = (0, 0)

        /// Moves the camera for the zoom being shown (including a pinch in progress) and
        /// turns the globe for the spin (including a drag), without rebuilding anything.
        func applyLive() {
            guard let control, let config = built, let builder, let globe else { return }
            SCNTransaction.begin()
            SCNTransaction.disableActions = true
            // Frame for the zoom being shown; one world unit is the globe radius.
            let h = Double(config.size.height)
            let zoom = GlobeSceneBuilder.clampZoom(control.zoom * Double(control.pinch), config)
            let r = GlobeSceneBuilder.baseRadius(config) * zoom
            control.radiusPts = r
            camera.orthographicScale = h / 2 / r
            cameraNode.simdPosition = SIMD3(0, GlobeSceneBuilder.cameraHeight(height: h, radius: r), 10)
            let d = control.spin(for: control.drag)
            let q = builder.rotation(panLat: control.panLat + d.lat, panLon: control.panLon + d.lon, radius: r)
            globe.simdOrientation = q
            // Keep airport markers the same size on screen at any zoom, and hide them once
            // they turn to the far side of the globe.
            let markerScale = SIMD3(repeating: Float(builder.radiusPts / r))
            for node in markers {
                node.simdScale = markerScale
                node.isHidden = q.act(node.simdPosition).z < 0.02
            }
            SCNTransaction.commit()
        }

        /// Marker nodes of the current globe, found once per rebuild instead of every frame.
        var markers: [SCNNode] = []

        init() {
            scene.background.contents = UIColor.clear
            camera.usesOrthographicProjection = true
            camera.zNear = 0.1
            camera.zFar = 20
            cameraNode.camera = camera
            scene.rootNode.addChildNode(cameraNode)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        view.isPlaying = true
        view.preferredFramesPerSecond = 120   // ProMotion where available; 60 elsewhere
        view.isUserInteractionEnabled = false   // gestures are handled in SwiftUI
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.cameraNode
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        guard config.size.width > 0, config.size.height > 0 else { return }
        let co = context.coordinator
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        if co.built != config {
            let builder = GlobeSceneBuilder(config)
            let reuse = co.builder.map { builder.canReuseDots(of: $0, builtAt: co.dotsPan) } ?? false
            let oldDots = reuse ? co.globe?.childNode(withName: GlobeSceneBuilder.dotsName, recursively: false) : nil
            let globe = builder.makeGlobe(reusing: oldDots)
            co.globe?.removeFromParentNode()
            co.scene.rootNode.addChildNode(globe)
            if !reuse { co.dotsPan = (config.panLat, config.panLon) }
            co.built = config
            co.builder = builder
            co.globe = globe
            var markers: [SCNNode] = []
            globe.enumerateChildNodes { node, _ in
                if node.name == GlobeSceneBuilder.marker { markers.append(node) }
            }
            co.markers = markers
            control.baseLat = builder.midLat
        }
        co.control = control
        control.live = { [weak co] in co?.applyLive() }
        SCNTransaction.commit()
        co.applyLive()
    }
}

// MARK: - Scene

private struct GlobeSceneBuilder {
    let c: GlobeConfig
    /// Globe radius in points; one world unit = this many points.
    let radiusPts: Double
    /// Screen rotation of the globe so the route midpoint sits up the screen.
    private(set) var orientation: simd_quatf
    let midLat: Double, midLon: Double
    let cameraY: Float

    /// Default globe radius in points: the route about 60% of the width, the globe never
    /// narrower than the screen.
    static func baseRadius(_ c: GlobeConfig) -> Double {
        let w = Double(c.size.width)
        let span = max(GreatCircle.angle(c.origin.coordinate, c.dest.coordinate), 0.05)
        return min(max(w * 0.3 / sin(span / 2), w * 0.95), w * 4)
    }

    /// Zoom range: out until the whole globe fits, in until the globe is 8 screens wide
    /// (past that the dots thin out).
    static func clampZoom(_ zoom: Double, _ c: GlobeConfig) -> Double {
        let w = Double(c.size.width), base = baseRadius(c)
        guard w > 0, base > 0 else { return 1 }
        return min(max(zoom, w * 0.38 / base), max(1, w * 8 / base))
    }

    init(_ c: GlobeConfig) {
        self.c = c
        let h = Double(c.size.height)
        radiusPts = Self.baseRadius(c) * c.zoom
        cameraY = Self.cameraHeight(height: h, radius: radiusPts)
        let mid = GreatCircle.interpolate(from: c.origin.coordinate, to: c.dest.coordinate, fraction: 0.5)
        midLat = mid.latitude
        midLon = mid.longitude
        orientation = .init(ix: 0, iy: 0, iz: 0, r: 1)
        orientation = rotation(panLat: c.panLat, panLon: c.panLon, radius: radiusPts)
    }

    // Framing: globe centre 60% down the screen, route midpoint ~36% down.

    /// Camera height (world units) that puts the globe centre 60% down the screen.
    static func cameraHeight(height h: Double, radius r: Double) -> Float { Float(h * 0.1 / r) }

    /// Globe rotation that brings the route midpoint, spun by `panLat`/`panLon` degrees, to
    /// ~36% down the screen for a globe of radius `r` points.
    func rotation(panLat: Double, panLon: Double, radius r: Double) -> simd_quatf {
        let lift = asin(min(0.9, Double(c.size.height) * 0.24 / r))
        let lat = min(max(midLat + panLat, -80), 80) * .pi / 180
        let lon = (midLon + panLon) * .pi / 180
        return simd_quatf(angle: Float(lat - lift), axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: Float(-lon), axis: SIMD3(0, 1, 0))
    }

    /// Points to world units.
    func pts(_ p: Double) -> Float { Float(p / radiusPts) }

    /// The globe and everything on it, sized for this zoom.
    /// `reusing` is the previous globe's dots node when `canReuseDots` allows it.
    func makeGlobe(reusing oldDots: SCNNode? = nil) -> SCNNode {
        let globe = SCNNode()
        globe.name = "globe"
        globe.simdOrientation = orientation

        globe.addChildNode(earth())
        globe.addChildNode(rimGlow())
        if let oldDots {
            oldDots.removeFromParentNode()
            globe.addChildNode(oldDots)
        } else {
            globe.addChildNode(dots())
        }
        for node in route() { globe.addChildNode(node) }
        globe.addChildNode(airport(c.origin, code: c.originCode, opacity: 1))
        globe.addChildNode(airport(c.dest, code: c.destCode, opacity: 0.7))
        globe.addChildNode(planeNode())
        return globe
    }

    // MARK: Earth

    private func earth() -> SCNNode {
        let sphere = SCNSphere(radius: 1)
        sphere.segmentCount = 96
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(hex: 0x231B25)
        sphere.firstMaterial = m
        return SCNNode(geometry: sphere)
    }

    /// Soft lilac rim on the limb (the design's atmosphere ring).
    private func rimGlow() -> SCNNode {
        let sphere = SCNSphere(radius: 1.012)
        sphere.segmentCount = 96
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.clear
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.shaderModifiers = [.fragment: """
            float rim = 1.0 - saturate(dot(normalize(_surface.normal), normalize(_surface.view)));
            float a = pow(rim, 4.0) * 0.55;
            _output.color = float4(0.66 * a, 0.61 * a, 0.67 * a, a);
            """]
        sphere.firstMaterial = m
        return SCNNode(geometry: sphere)
    }

    /// Land dots: Fibonacci sphere points on land, as small round quads, dimmer toward the limb.
    private func dots() -> SCNNode {
        let spacingPts = 6.2
        let n = Int(min(4 * Double.pi * radiusPts * radiusPts / (spacingPts * spacingPts), 600_000))
        let half = pts(1.35)
        // Only build dots that face the camera and land on screen.
        // Cover what is on screen at the most zoomed-out view of this level (radius / √2),
        // plus margin for a drag, and a little past the limb.
        let halfW = Float(c.size.width * 1.1 / radiusPts) + 0.05
        let halfH = Float(c.size.height * 1.1 / radiusPts) + 0.05

        let all = dotsCoverWholeGlobe
        var b = QuadBatch()
        b.reserve(n / 6)
        for pf in LandDots.points(count: n) {
            let s = orientation.act(pf)
            // Small enough: lay out the whole globe once, so spinning never needs new dots.
            guard all || (s.z > -0.3 && abs(s.x) < halfW && abs(s.y - cameraY) < halfH) else { continue }
            let alpha: Float = s.z > 0.6 ? 0.62 : (s.z > 0.3 ? 0.42 : 0.22)
            b.add(center: pf * 1.002, forward: nil, half: half, color: SIMD4(1, 1, 1, alpha))
        }
        let m = flatMaterial(GlobeImages.dot, color: UIColor(hex: 0xD9CFDB))
        let node = SCNNode(geometry: b.geometry(material: m))
        node.name = Self.dotsName
        return node
    }

    static let dotsName = "dots"

    /// Fibonacci points for this zoom (before keeping only land).
    private var dotCount: Int {
        let spacingPts = 6.2
        return Int(min(4 * Double.pi * radiusPts * radiusPts / (spacingPts * spacingPts), 600_000))
    }

    /// Up to ~150k points (~45k land dots) the whole globe is cheap to draw, so it's built
    /// in full and turning it never rebuilds the dots.
    var dotsCoverWholeGlobe: Bool { dotCount <= 150_000 }

    /// Whether the previous globe's dots still fit this one: same layout, and either they
    /// cover the whole globe or the spin since they were culled stays inside their margin
    /// (about half a screen).
    func canReuseDots(of old: GlobeSceneBuilder, builtAt pan: (lat: Double, lon: Double)) -> Bool {
        guard old.c.size == c.size, old.c.zoom == c.zoom, old.c.origin == c.origin, old.c.dest == c.dest else { return false }
        if dotsCoverWholeGlobe { return true }
        let moved = max(abs(c.panLat - pan.lat), abs(c.panLon - pan.lon) * cos(midLat * .pi / 180))
        let movedPts = moved * .pi / 180 * radiusPts
        return movedPts < 0.5 * Double(min(c.size.width, c.size.height))
    }


    // MARK: Route

    private func route() -> [SCNNode] {
        let planeC = c.plane.coordinate, destC = c.dest.coordinate
        // The recorded track starts after takeoff (first radar fix), so join it to the
        // departure airport; it ends at the plane.
        let flown: [CLLocationCoordinate2D] = c.track.count > 1
            ? [c.origin.coordinate] + c.track.map(\.coordinate) + [planeC]
            : GreatCircle.points(from: c.origin.coordinate, to: planeC, steps: 64)
        let ahead = GreatCircle.points(from: planeC, to: destC, steps: 96)

        let flownPts = flown.map { vec($0) * 1.004 }
        let aheadPts = ahead.map { vec($0) * 1.004 }

        var nodes: [SCNNode] = []
        if flownPts.count > 1 {
            nodes.append(ribbon(flownPts, width: pts(7), color: c.accent.withAlphaComponent(0.25)))
            nodes.append(ribbon(flownPts, width: pts(2.4), color: c.accent))
        }
        // Dashes ahead: 2pt on, 5pt off.
        nodes.append(dashes(aheadPts, on: pts(2.5), off: pts(5), width: pts(1.6), color: UIColor.white.withAlphaComponent(0.38)))
        return nodes
    }

    private func ribbon(_ p: [SIMD3<Float>], width: Float, color: UIColor) -> SCNNode {
        var b = QuadBatch()
        for i in 0..<(p.count - 1) {
            b.addSegment(p[i], p[i + 1], width: width)
        }
        return SCNNode(geometry: b.geometry(material: flatMaterial(nil, color: color)))
    }

    private func dashes(_ p: [SIMD3<Float>], on: Float, off: Float, width: Float, color: UIColor) -> SCNNode {
        var b = QuadBatch()
        var drawing = true, left = on
        for i in 0..<max(p.count - 1, 0) {
            var a = p[i]
            let end = p[i + 1]
            var segLen = simd_length(end - a)
            while segLen > 1e-6 {
                let step = min(left, segLen)
                let bpt = a + (end - a) * (step / segLen)
                if drawing { b.addSegment(a, bpt, width: width) }
                a = bpt
                segLen -= step
                left -= step
                if left <= 1e-6 { drawing.toggle(); left = drawing ? on : off }
            }
        }
        return SCNNode(geometry: b.geometry(material: flatMaterial(nil, color: color)))
    }

    // MARK: Markers

    /// Airport ring and IATA label. Both face the camera so the ring stays a true circle
    /// even near the edge of the globe.
    private func airport(_ at: LatLon, code: String, opacity: CGFloat) -> SCNNode {
        let holder = SCNNode()
        holder.simdPosition = vec(at.coordinate) * 1.005
        holder.constraints = [SCNBillboardConstraint()]
        holder.name = Self.marker

        let disc = SCNPlane(width: CGFloat(pts(11)), height: CGFloat(pts(11)))
        disc.firstMaterial = overlayMaterial(GlobeImages.ring)
        let ring = SCNNode(geometry: disc)
        ring.renderingOrder = 10
        ring.opacity = opacity
        holder.addChildNode(ring)

        // Label offset down-right on screen.
        let img = GlobeImages.label(code)
        let plane = SCNPlane(width: CGFloat(pts(Double(img.size.width))), height: CGFloat(pts(Double(img.size.height))))
        plane.firstMaterial = overlayMaterial(img)
        let label = SCNNode(geometry: plane)
        label.renderingOrder = 11
        label.simdPosition = SIMD3(pts(Double(img.size.width) / 2 + 8), -pts(14), 0)
        holder.addChildNode(label)
        return holder
    }

    private func planeNode() -> SCNNode {
        let planeC = c.plane.coordinate
        let p = vec(planeC) * 1.006
        let next = vec(GreatCircle.interpolate(from: planeC, to: c.dest.coordinate, fraction: 0.02))
        var forward = next - vec(planeC)
        if simd_length(forward) < 1e-6 { forward = SIMD3(0, 1, 0) }

        let node = SCNNode()
        var b = QuadBatch()
        b.add(center: p, forward: forward, half: pts(12), color: SIMD4(1, 1, 1, 1))
        node.addChildNode(SCNNode(geometry: b.geometry(material: flatMaterial(GlobeImages.plane(c.accent), color: .white))))

        // Pulsing halo.
        // Faces the camera so it stays a true circle.
        let disc = SCNPlane(width: CGFloat(pts(14)), height: CGFloat(pts(14)))
        disc.firstMaterial = overlayMaterial(GlobeImages.halo(c.accent))
        let halo = SCNNode(geometry: disc)
        halo.renderingOrder = 10
        let pivot = SCNNode()
        pivot.simdPosition = p
        pivot.constraints = [SCNBillboardConstraint()]
        pivot.name = Self.marker
        pivot.addChildNode(halo)
        halo.opacity = 0.55
        let pulse = SCNAction.group([.scale(to: 3.1, duration: 2.2), .fadeOut(duration: 2.2)])
        pulse.timingMode = .easeOut
        let reset = SCNAction.group([.scale(to: 1, duration: 0), .fadeOpacity(to: 0.55, duration: 0)])
        halo.runAction(.repeatForever(.sequence([pulse, reset])))
        node.addChildNode(pivot)
        return node
    }

    // MARK: Helpers

    private func vec(_ c: CLLocationCoordinate2D) -> SIMD3<Float> {
        let la = c.latitude * .pi / 180, lo = c.longitude * .pi / 180
        return SIMD3(Float(cos(la) * sin(lo)), Float(sin(la)), Float(cos(la) * cos(lo)))
    }

    /// Name of the camera-facing markers (airports, plane halo). They are drawn on top of
    /// the globe without depth testing, so the view hides the ones on the far side.
    static let marker = "marker"

    /// Drawn over everything (no depth test), for camera-facing labels and rings that the
    /// globe's curve would otherwise cut through.
    private func overlayMaterial(_ image: UIImage) -> SCNMaterial {
        let m = flatMaterial(image, color: .white)
        m.readsFromDepthBuffer = false
        return m
    }

    private func flatMaterial(_ image: UIImage?, color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image ?? color
        if image != nil { m.multiply.contents = color }
        m.isDoubleSided = true
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = true
        return m
    }
}

// MARK: - Geometry batching

/// Collects quads tangent to the sphere into one geometry (one draw call).
private struct QuadBatch {
    private var positions: [SCNVector3] = []
    private var uvs: [CGPoint] = []
    private var colors: [SIMD4<Float>] = []
    private var indices: [UInt32] = []

    mutating func reserve(_ quads: Int) {
        positions.reserveCapacity(quads * 4); uvs.reserveCapacity(quads * 4)
        colors.reserveCapacity(quads * 4); indices.reserveCapacity(quads * 6)
    }

    /// Square quad centred on `center`, lying on the sphere; its top edge points along `forward`.
    mutating func add(center: SIMD3<Float>, forward: SIMD3<Float>?, half: Float, color: SIMD4<Float>) {
        let n = simd_normalize(center == .zero ? SIMD3(0, 0, 1) : center)
        var f = forward ?? SIMD3(0, 1, 0)
        f = f - n * simd_dot(f, n)
        if simd_length(f) < 1e-5 { f = simd_cross(n, SIMD3(1, 0, 0)) }
        f = simd_normalize(f)
        let r = simd_normalize(simd_cross(f, n))
        quad(center - r * half + f * half, center + r * half + f * half,
             center + r * half - f * half, center - r * half - f * half, color: color)
    }

    /// A flat band from a to b, lying on the sphere.
    mutating func addSegment(_ a: SIMD3<Float>, _ b: SIMD3<Float>, width: Float) {
        let d = b - a
        guard simd_length(d) > 1e-7 else { return }
        let n = simd_normalize((a + b) / 2)
        let side = simd_normalize(simd_cross(d, n)) * (width / 2)
        quad(a - side, b - side, b + side, a + side, color: SIMD4(1, 1, 1, 1))
    }

    private mutating func quad(_ tl: SIMD3<Float>, _ tr: SIMD3<Float>, _ br: SIMD3<Float>, _ bl: SIMD3<Float>, color: SIMD4<Float>) {
        let base = UInt32(positions.count)
        for v in [tl, tr, br, bl] { positions.append(SCNVector3(v.x, v.y, v.z)) }
        uvs += [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        colors += [color, color, color, color]
        indices += [base, base + 3, base + 2, base, base + 2, base + 1]
    }

    func geometry(material: SCNMaterial) -> SCNGeometry {
        let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let colorSource = SCNGeometrySource(data: colorData, semantic: .color, vectorCount: colors.count,
                                            usesFloatComponents: true, componentsPerVector: 4,
                                            bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                            dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: positions),
                                      SCNGeometrySource(textureCoordinates: uvs),
                                      colorSource],
                            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        g.firstMaterial = material
        return g
    }
}

// MARK: - Textures

private enum GlobeImages {
    static let dot: UIImage = render(CGSize(width: 32, height: 32)) { ctx, s in
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(origin: .zero, size: s).insetBy(dx: 1, dy: 1))
    }

    static let ring: UIImage = render(CGSize(width: 44, height: 44)) { ctx, s in
        let r = CGRect(origin: .zero, size: s).insetBy(dx: 6, dy: 6)
        ctx.setFillColor(UIColor(hex: 0x1D161E).cgColor)
        ctx.fillEllipse(in: r)
        ctx.setStrokeColor(UIColor.white.cgColor)
        ctx.setLineWidth(8)
        ctx.strokeEllipse(in: r)
    }

    private static var cache: [String: UIImage] = [:]

    /// Textures are drawn once and kept; the globe is rebuilt often.
    private static func cached(_ key: String, _ make: () -> UIImage) -> UIImage {
        if let img = cache[key] { return img }
        let img = make()
        cache[key] = img
        return img
    }

    static func halo(_ color: UIColor) -> UIImage {
        cached("halo\(color.hashValue)") { haloImage(color) }
    }

    static func plane(_ color: UIColor) -> UIImage {
        cached("plane\(color.hashValue)") { planeImage(color) }
    }

    static func label(_ text: String) -> UIImage {
        cached("label" + text) { labelImage(text) }
    }

    private static func haloImage(_ color: UIColor) -> UIImage {
        render(CGSize(width: 56, height: 56)) { ctx, s in
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(5)
            ctx.strokeEllipse(in: CGRect(origin: .zero, size: s).insetBy(dx: 4, dy: 4))
        }
    }

    private static func planeImage(_ color: UIColor) -> UIImage {
        render(CGSize(width: 96, height: 96)) { ctx, _ in
            ctx.scaleBy(x: 4, y: 4)
            let path = PlaneGlyph.path.cgPath
            ctx.addPath(path)
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(UIColor(hex: 0x1D161E).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
    }

    private static func labelImage(_ text: String) -> UIImage {
        let font = UIFont(name: "Outfit", size: 12).map { UIFontMetrics.default.scaledFont(for: $0) } ?? .systemFont(ofSize: 12, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font.withWeight(.semibold), .foregroundColor: UIColor.white, .kern: 1.4,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let canvas = CGSize(width: ceil(size.width) + 2, height: ceil(size.height) + 2)
        return UIGraphicsImageRenderer(size: canvas).image { _ in
            (text as NSString).draw(at: CGPoint(x: 1, y: 1), withAttributes: attrs)
        }
    }

    private static func render(_ size: CGSize, _ draw: (CGContext, CGSize) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { draw($0.cgContext, size) }
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let d = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: d, size: pointSize)
    }
}

// MARK: - Great circles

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


// MARK: - Land dot cache


/// Unit vectors of the Fibonacci-sphere points that fall on land, per point count. Working
/// these out (trig and a land lookup for every point) is the slow part of drawing the globe,
/// and the count only changes per zoom level, so keep the last few.
private enum LandDots {
    private static var cache: [Int: [SIMD3<Float>]] = [:]
    private static var order: [Int] = []

    static func points(count n: Int) -> [SIMD3<Float>] {
        if let hit = cache[n] { return hit }
        let golden = Double.pi * (3 - 5.0.squareRoot())
        var out: [SIMD3<Float>] = []
        out.reserveCapacity(n / 3)
        for i in 0..<n {
            let y = 1 - 2 * (Double(i) + 0.5) / Double(n)
            let r = (1 - y * y).squareRoot()
            let t = golden * Double(i)
            let x = r * sin(t), z = r * cos(t)
            guard LandMask.isLand(lat: asin(y) * 180 / .pi, lon: atan2(x, z) * 180 / .pi) else { continue }
            out.append(SIMD3(Float(x), Float(y), Float(z)))
        }
        cache[n] = out
        order.append(n)
        if order.count > 3 { cache[order.removeFirst()] = nil }
        return out
    }
}
