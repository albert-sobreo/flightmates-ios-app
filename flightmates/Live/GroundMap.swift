import SwiftUI
import MapKit

/// Map hero for taxi, approach and landed: a muted Apple map with the track drawn in ink
/// (dashed where predicted), the plane, and the airport the flight is near.
struct GroundMap: View {
    let track: [FlightPosition]
    let plane: CLLocationCoordinate2D
    let heading: Double
    let airport: Airport
    /// Meters of map shown around the plane.
    let span: CLLocationDistance
    @Binding var camera: MapCameraPosition

    var body: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom, .rotate]) {
            let observed = track.filter { !$0.isPredicted }.map(\.coordinate)
            if observed.count > 1 {
                MapPolyline(coordinates: observed)
                    .stroke(Palette.ink, style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
            }
            let predicted = track.drop { !$0.isPredicted }.map(\.coordinate)
            if predicted.count > 1 {
                MapPolyline(coordinates: predicted)
                    .stroke(Palette.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [3, 5]))
            }
            Annotation(airport.iata, coordinate: CLLocationCoordinate2D(latitude: airport.lat, longitude: airport.lon), anchor: .center) {
                Circle().fill(Palette.card).stroke(Palette.ink, lineWidth: 2.4).frame(width: 10, height: 10)
            }
            .annotationTitles(.hidden)
            Annotation("Plane", coordinate: plane, anchor: .center) {
                ZStack {
                    Circle().fill(Palette.ink.opacity(0.08)).frame(width: 44, height: 44)
                    PlaneShape()
                        .fill(Palette.ink)
                        .stroke(Palette.card, lineWidth: 1.2)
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
