import SwiftUI
import MapKit

/// Map hero for taxi, approach and landed: a muted Apple map with the flight line in yellow
/// (solid where flown, dashed for the rest of the way to the destination), the plane, and
/// both airports.
struct GroundMap: View {
    let track: [FlightPosition]
    let plane: CLLocationCoordinate2D
    let heading: Double
    let origin: Airport
    let dest: Airport
    /// Meters of map shown around the plane.
    let span: CLLocationDistance
    @Binding var camera: MapCameraPosition

    /// Flown: the track so far (or the great circle from the origin when there is no track
    /// yet), ending at the plane.
    private var flown: [CLLocationCoordinate2D] {
        let points = track.map(\.coordinate)
        if points.isEmpty { return GreatCircle.points(from: origin.coordinate, to: plane, steps: 48) }
        // The recorded track starts at the first radar fix after takeoff; join it to the airport.
        return [origin.coordinate] + points + [plane]
    }

    /// Still to fly: the great circle from the plane to the destination.
    private var ahead: [CLLocationCoordinate2D] {
        GreatCircle.points(from: plane, to: dest.coordinate, steps: 48)
    }

    var body: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom, .rotate]) {
            // Dark casing under the yellow so it reads on the light map.
            MapPolyline(coordinates: flown)
                .stroke(Palette.hero.opacity(0.55), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: flown)
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: ahead)
                .stroke(Palette.hero.opacity(0.45), style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [6, 7]))
            MapPolyline(coordinates: ahead)
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 7]))
            ForEach([origin, dest], id: \.iata) { airport in
                Annotation(airport.iata, coordinate: airport.coordinate, anchor: .center) {
                    Circle().fill(Palette.card).stroke(Palette.ink, lineWidth: 2.4).frame(width: 10, height: 10)
                }
                .annotationTitles(.hidden)
            }
            Annotation("Plane", coordinate: plane, anchor: .center) {
                ZStack {
                    Circle().fill(Palette.accent.opacity(0.18)).frame(width: 44, height: 44)
                    PlaneShape()
                        .fill(Palette.accent)
                        .stroke(Palette.hero, lineWidth: 1.2)
                        .frame(width: 28, height: 28)
                        .rotationEffect(.degrees(heading))
                }
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .mapControlVisibility(.hidden)
    }

    static func camera(on plane: CLLocationCoordinate2D, heading: Double, span: CLLocationDistance) -> MapCameraPosition {
        .camera(MapCamera(centerCoordinate: plane, distance: span, heading: 0, pitch: 0))
    }
}

/// The design's plane glyph as a Shape (nose up), scaled to its frame.
struct PlaneShape: Shape {
    func path(in rect: CGRect) -> Path {
        PlaneGlyph.path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24)
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}

extension FlightPosition {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}
