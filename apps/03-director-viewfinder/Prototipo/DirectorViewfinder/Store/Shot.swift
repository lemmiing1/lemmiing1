import Foundation

/// Metadatos de un plano capturado. Se serializa como `shot.json` dentro de la
/// carpeta del plano (Application Support/Shots/<uuid>/).
struct Shot: Codable, Identifiable, Hashable {
    static let currentSchema = 1

    var schemaVersion: Int = Shot.currentSchema
    var id: UUID
    var createdAt: Date

    // Claqueta
    var project: String
    var scene: String
    var shotLabel: String
    var take: String
    var notes: String

    // Cámara y óptica simuladas
    var cameraID: String
    var cameraName: String
    var modeName: String
    var sensorWidthMM: Double
    var sensorHeightMM: Double
    var lensName: String
    var focalLengthMM: Double
    var squeeze: Double
    var deliveryAspectName: String
    var deliveryAspect: Double?

    // Resultado del cálculo
    var horizontalFOV: Double
    var verticalFOV: Double
    var equivalentFocalFF: Double
    var phoneZoomFactor: Double
    var outOfRange: Bool

    // Localización (opcional)
    var latitude: Double?
    var longitude: Double?
    var altitude: Double?
    var horizontalAccuracy: Double?

    // Ficheros (relativos a la carpeta del plano)
    var originalFile: String
    var framedFile: String?

    // Trazabilidad
    var deviceModel: String
    var appVersion: String
    /// true si el plano se reconstruyó desde una imagen huérfana tras un cierre inesperado.
    var recovered: Bool = false

    var slateText: String {
        "Esc. \(scene) · Pl. \(shotLabel) · T\(take)"
    }
}
