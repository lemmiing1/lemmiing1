import CoreImage
import UIKit

/// Parámetros del "look" nocturno (day-for-night). Todos ajustables desde la UI.
struct NightLook: Equatable, Codable, Sendable {
    /// Subexposición global en pasos (la técnica clásica DFN usa ~−2 EV).
    var exposureEV: Double = -2.0
    /// "Balance de tungsteno": se declara que la luz de la escena era de X K y se corrige a 6500 K.
    /// Valores bajos (3200–4000) enfrían la imagen como al rodar DFN con balance tungsteno en exteriores.
    var tungstenBalanceKelvin: Double = 3800
    /// 0…1: desplazamiento de Purkinje (rojos apagados, azules/verdes ligeramente realzados).
    var moonTint: Double = 0.6
    var saturation: Double = 0.35
    var contrast: Double = 1.08
    /// 0…1: oscurecimiento extra del cielo (máscara de cielo o degradado tipo ND degradado).
    var skyDarkening: Double = 0.6
    /// 0…1: oscurecimiento extra de lo lejano (requiere profundidad LiDAR).
    var depthFalloff: Double = 0.5
    var vignette: Double = 1.0
    /// 0…1: grano/ruido de sensor a ISO alto.
    var grain: Double = 0.25
    var addStars: Bool = false

    static let moonlight = NightLook()
}

/// Entrada de la simulación.
struct NightInput {
    var image: UIImage
    /// Profundidad en METROS (p. ej. ARFrame.sceneDepth.depthMap), mismo encuadre/orientación que `image`.
    var depth: CIImage?
    /// Máscara de cielo (blanco = cielo). Si es nil se usa el segmentador o un degradado.
    var skyMask: CIImage?
}

enum NightSimulatorError: LocalizedError {
    case invalidInput
    case renderFailed
    case notConfigured
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput: return "Imagen no válida"
        case .renderFailed: return "No se pudo renderizar"
        case .notConfigured: return "El backend de IA en la nube no está configurado (prototipo)"
        case .server(let msg): return "Error del servidor: \(msg)"
        }
    }
}

/// Backend intercambiable de simulación nocturna.
protocol NightSimulator {
    var displayName: String { get }
    var isOnDevice: Bool { get }
    /// Coste marginal estimado por imagen en USD (0 en el dispositivo).
    var estimatedCostPerImageUSD: Double { get }
    func simulateNight(_ input: NightInput, look: NightLook) async throws -> UIImage
}

/// Segmentación de cielo enchufable (Core ML). Devuelve máscara en escala de grises del tamaño de la imagen.
protocol SkySegmenter {
    func skyMask(for image: CIImage) -> CIImage?
}

extension UIImage {
    /// Normaliza orientación y limita tamaño (las previsualizaciones a ~1600 px van a 60 fps de sobra).
    func normalized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        let scale = longest > 0 ? min(1, maxDimension / longest) : 1
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
