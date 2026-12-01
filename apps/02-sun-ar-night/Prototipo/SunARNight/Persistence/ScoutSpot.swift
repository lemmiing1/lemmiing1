import Foundation
import SwiftData
import SwiftUI

/// Localización guardada (SwiftData, iOS 17+). En el MVP se sincronizaría con CloudKit.
@Model
final class ScoutSpot {
    var name: String
    var latitude: Double
    var longitude: Double
    var createdAt: Date
    var plannedDate: Date
    /// Calibración manual de rumbo aplicada al guardar.
    var headingOffset: Double
    /// Azimut hacia el que apuntaba la cámara (encuadre del plano).
    var cameraAzimuth: Double?
    var notes: String
    @Attribute(.externalStorage) var nightPreviewJPEG: Data?

    init(name: String, latitude: Double, longitude: Double, plannedDate: Date,
         headingOffset: Double = 0, notes: String = "") {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.createdAt = Date()
        self.plannedDate = plannedDate
        self.headingOffset = headingOffset
        self.cameraAzimuth = nil
        self.notes = notes
        self.nightPreviewJPEG = nil
    }
}

/// Lista de localizaciones guardadas con su golden hour de tarde.
struct SpotsView: View {
    @Query(sort: \ScoutSpot.createdAt, order: .reverse) private var spots: [ScoutSpot]
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            List {
                if spots.isEmpty {
                    Text("Guarda una localización desde la pestaña Sol AR.").foregroundStyle(.secondary)
                }
                ForEach(spots) { spot in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spot.name).font(.headline)
                        Text(String(format: "%.5f, %.5f", spot.latitude, spot.longitude))
                            .font(.caption.monospacedDigit())
                        Text(summary(for: spot)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    for i in offsets { modelContext.delete(spots[i]) }
                }
            }
            .navigationTitle("Localizaciones")
        }
    }

    private func summary(for spot: ScoutSpot) -> String {
        let day = SolarEngine.day(containing: spot.plannedDate, latitude: spot.latitude,
                                  longitude: spot.longitude, timeZone: .current)
        let f = DateFormatter()
        f.dateFormat = "d MMM HH:mm"
        let g = day.goldenHourEvening.map { "golden \(f.string(from: $0.start))" } ?? "sin golden hour"
        let s = day.sunset.map { "ocaso \(f.string(from: $0))" } ?? "sin ocaso"
        let az = spot.cameraAzimuth.map { String(format: " · cámara %.0f°", $0) } ?? ""
        return "\(g) · \(s)\(az)"
    }
}
