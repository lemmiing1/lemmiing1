import CoreLocation
import Foundation
import UIKit

/// Aspect ratios de entrega que se dibujan como máscara dentro del encuadre.
struct DeliveryAspect: Identifiable, Hashable {
    var id: String
    var name: String
    var value: Double?   // nil = sin máscara (área de sensor completa)

    static let all: [DeliveryAspect] = [
        .init(id: "none", name: "Sensor completo", value: nil),
        .init(id: "2.39", name: "2.39:1 Scope", value: 2.39),
        .init(id: "2.00", name: "2.00:1", value: 2.0),
        .init(id: "1.85", name: "1.85:1 Flat", value: 1.85),
        .init(id: "16:9", name: "16:9", value: 16.0 / 9.0),
        .init(id: "4:3", name: "4:3", value: 4.0 / 3.0),
        .init(id: "1:1", name: "1:1", value: 1.0),
        .init(id: "4:5", name: "4:5", value: 0.8),
        .init(id: "9:16", name: "9:16 Vertical", value: 9.0 / 16.0)
    ]
}

/// Estado de la configuración del visor + datos de claqueta. Recuerda la última
/// selección en UserDefaults (comodidad, no datos críticos).
@MainActor
final class ViewfinderModel: ObservableObject {
    let database: CameraDatabase
    private let defaults = UserDefaults.standard

    @Published var cameraID: String { didSet { cameraChanged() } }
    @Published var modeID: String { didSet { persist() } }
    @Published var lensID: String { didSet { lensChanged() } }
    @Published var focalMM: Double { didSet { persist() } }
    @Published var deliveryID: String { didSet { persist() } }

    @Published var project: String { didSet { persist() } }
    @Published var scene: String { didSet { persist() } }
    @Published var shotLabel: String { didSet { persist() } }
    @Published var take: String { didSet { persist() } }
    @Published var notes: String = ""

    init(database: CameraDatabase) {
        self.database = database
        let d = UserDefaults.standard
        let cam = database.camera(id: d.string(forKey: "cameraID") ?? "") ?? database.cameras[0]
        let lens = database.lens(id: d.string(forKey: "lensID") ?? "") ?? database.lenses[0]
        cameraID = cam.id
        modeID = cam.modes.first { $0.id == d.string(forKey: "modeID") }?.id ?? cam.modes[0].id
        lensID = lens.id
        let savedFocal = d.double(forKey: "focalMM")
        focalMM = lens.selectableFocals.contains(savedFocal) ? savedFocal : (lens.selectableFocals.first { $0 >= 35 } ?? lens.selectableFocals[0])
        deliveryID = d.string(forKey: "deliveryID") ?? "none"
        project = d.string(forKey: "project") ?? ""
        scene = d.string(forKey: "scene") ?? "1"
        shotLabel = d.string(forKey: "shotLabel") ?? "1"
        take = d.string(forKey: "take") ?? "1"
    }

    // MARK: - Selección actual

    var camera: CameraBody { database.camera(id: cameraID) ?? database.cameras[0] }
    var mode: RecordingMode { camera.modes.first { $0.id == modeID } ?? camera.modes[0] }
    var lens: LensSet { database.lens(id: lensID) ?? database.lenses[0] }
    var delivery: DeliveryAspect { DeliveryAspect.all.first { $0.id == deliveryID } ?? DeliveryAspect.all[0] }

    var fieldOfView: LensMath.FieldOfView {
        LensMath.fieldOfView(widthMM: mode.widthMM, heightMM: mode.heightMM, focalMM: focalMM, squeeze: lens.squeeze)
    }

    var horizontalEquivalentFF: Double {
        LensMath.horizontalEquivalentFocal(focalMM: focalMM, widthMM: mode.widthMM, squeeze: lens.squeeze)
    }

    var vignettes: Bool {
        LensMath.vignettes(imageCircleMM: lens.imageCircleMM, widthMM: mode.widthMM, heightMM: mode.heightMM)
    }

    var dataIsUnverified: Bool { !mode.verified || !lens.verified }

    func solution(for phone: LensMath.PhoneLens) -> LensMath.ViewfinderSolution {
        let f = fieldOfView
        return LensMath.solve(targetHorizontalFOV: f.horizontal, targetVerticalFOV: f.vertical, on: phone)
    }

    var summary: String {
        let sq = lens.squeeze > 1 ? " \(String(format: "%g", lens.squeeze))x" : ""
        return "\(camera.model) · \(mode.name) · \(String(format: "%.0f", focalMM)) mm\(sq)"
    }

    // MARK: - Acciones

    func stepFocal(_ direction: Int) {
        let list = lens.selectableFocals
        guard let idx = list.firstIndex(where: { $0 >= focalMM }) ?? list.indices.last else { return }
        let next = min(max(idx + direction, 0), list.count - 1)
        focalMM = list[next]
    }

    /// Incrementa la toma si es numérica (tras guardar un plano).
    func advanceTake() {
        if let n = Int(take) { take = String(n + 1) }
    }

    func makeShot(solution: LensMath.ViewfinderSolution, location: CLLocation?) -> Shot {
        let f = fieldOfView
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return Shot(id: UUID(), createdAt: Date(), project: project, scene: scene, shotLabel: shotLabel, take: take,
                    notes: notes, cameraID: camera.id, cameraName: camera.displayName, modeName: mode.name,
                    sensorWidthMM: mode.widthMM, sensorHeightMM: mode.heightMM, lensName: lens.displayName,
                    focalLengthMM: focalMM, squeeze: lens.squeeze, deliveryAspectName: delivery.name,
                    deliveryAspect: delivery.value, horizontalFOV: f.horizontal, verticalFOV: f.vertical,
                    equivalentFocalFF: horizontalEquivalentFF, phoneZoomFactor: solution.zoomFactor,
                    outOfRange: solution.isOutOfRange,
                    latitude: location?.coordinate.latitude, longitude: location?.coordinate.longitude,
                    altitude: location?.altitude, horizontalAccuracy: location?.horizontalAccuracy,
                    originalFile: ShotFiles.original, framedFile: nil,
                    deviceModel: UIDevice.current.model, appVersion: version)
    }

    // MARK: - Privado

    private func cameraChanged() {
        if !camera.modes.contains(where: { $0.id == modeID }) { modeID = camera.modes[0].id }
        persist()
    }

    private func lensChanged() {
        let list = lens.selectableFocals
        if !list.contains(focalMM) {
            // Focal más cercana a la actual dentro del nuevo set.
            focalMM = list.min(by: { abs($0 - focalMM) < abs($1 - focalMM) }) ?? focalMM
        }
        persist()
    }

    private func persist() {
        defaults.set(cameraID, forKey: "cameraID")
        defaults.set(modeID, forKey: "modeID")
        defaults.set(lensID, forKey: "lensID")
        defaults.set(focalMM, forKey: "focalMM")
        defaults.set(deliveryID, forKey: "deliveryID")
        defaults.set(project, forKey: "project")
        defaults.set(scene, forKey: "scene")
        defaults.set(shotLabel, forKey: "shotLabel")
        defaults.set(take, forKey: "take")
    }
}
