import Foundation

// LensMath: matemática pura (solo Foundation, sin UIKit/AVFoundation) para poder
// testearla en XCTest y reproducirla 1:1 en tools/validate_lensmath.py.
// Convención: ángulos en GRADOS hacia fuera, radianes solo internamente.

public enum LensMath {

    /// Diagonal del formato de referencia full frame 36 x 24 mm (≈ 43.27 mm).
    public static let fullFrameDiagonalMM: Double = (36.0 * 36.0 + 24.0 * 24.0).squareRoot()

    // MARK: - Conversión básica

    @inline(__always) static func deg(_ rad: Double) -> Double { rad * 180.0 / .pi }
    @inline(__always) static func rad(_ deg: Double) -> Double { deg * .pi / 180.0 }

    /// Ángulo de visión (grados) que cubre una dimensión `dimensionMM` del sensor
    /// con una focal `focalMM` (lente rectilínea enfocada a infinito): 2·atan(d / 2f).
    public static func angleOfView(dimensionMM: Double, focalMM: Double) -> Double {
        precondition(dimensionMM > 0 && focalMM > 0, "dimensiones y focal deben ser > 0")
        return deg(2.0 * atan(dimensionMM / (2.0 * focalMM)))
    }

    /// Focal necesaria para obtener un ángulo `angleDeg` sobre una dimensión dada.
    public static func focalLength(forAngle angleDeg: Double, dimensionMM: Double) -> Double {
        precondition(angleDeg > 0 && angleDeg < 180, "ángulo fuera de rango")
        return dimensionMM / (2.0 * tan(rad(angleDeg) / 2.0))
    }

    public static func diagonal(widthMM: Double, heightMM: Double) -> Double {
        (widthMM * widthMM + heightMM * heightMM).squareRoot()
    }

    /// Factor de recorte respecto a full frame (por diagonal, convención fotográfica).
    public static func cropFactor(widthMM: Double, heightMM: Double) -> Double {
        fullFrameDiagonalMM / diagonal(widthMM: widthMM, heightMM: heightMM)
    }

    /// Focal equivalente en full frame (por diagonal). Para anamórficos usar
    /// `horizontalEquivalentFocal`, que es lo que de verdad le importa al operador.
    public static func equivalentFocal(focalMM: Double, widthMM: Double, heightMM: Double) -> Double {
        focalMM * cropFactor(widthMM: widthMM, heightMM: heightMM)
    }

    /// Focal full frame (36 mm de ancho) que da el MISMO ángulo horizontal,
    /// teniendo en cuenta el squeeze anamórfico.
    public static func horizontalEquivalentFocal(focalMM: Double, widthMM: Double, squeeze: Double = 1.0) -> Double {
        focalMM * 36.0 / (widthMM * squeeze)
    }

    // MARK: - Campo de visión de una combinación cámara + objetivo

    public struct FieldOfView: Equatable, Codable {
        public var horizontal: Double
        public var vertical: Double
        public var diagonal: Double
        /// Relación de aspecto de la imagen YA desanamorfizada (ancho·squeeze / alto).
        public var desqueezedAspect: Double
    }

    /// FOV de un modo de grabación con una focal y un squeeze anamórfico.
    /// Un anamórfico de squeeze `s` comprime horizontalmente: el ángulo horizontal
    /// equivale al de un sensor `s` veces más ancho con la misma focal.
    public static func fieldOfView(widthMM: Double, heightMM: Double, focalMM: Double, squeeze: Double = 1.0) -> FieldOfView {
        precondition(squeeze >= 1.0, "squeeze >= 1")
        let effW = widthMM * squeeze
        return FieldOfView(
            horizontal: angleOfView(dimensionMM: effW, focalMM: focalMM),
            vertical: angleOfView(dimensionMM: heightMM, focalMM: focalMM),
            diagonal: angleOfView(dimensionMM: diagonal(widthMM: effW, heightMM: heightMM), focalMM: focalMM),
            desqueezedAspect: effW / heightMM
        )
    }

    // MARK: - Cámaras del iPhone

    /// Descripción de una cámara del móvil tal y como la ve el visor.
    /// `horizontalFOV` debe venir de `AVCaptureDevice.Format.videoFieldOfView`
    /// (horizontal, en grados, a zoom 1.0) del formato ACTIVO.
    public struct PhoneLens: Equatable, Codable {
        public var id: String
        public var horizontalFOV: Double
        /// ancho/alto del formato activo en apaisado (p. ej. 4032/3024 = 1.333).
        public var aspect: Double
        public var minZoom: Double
        public var maxZoom: Double

        public init(id: String, horizontalFOV: Double, aspect: Double, minZoom: Double = 1.0, maxZoom: Double = 10.0) {
            self.id = id
            self.horizontalFOV = horizontalFOV
            self.aspect = aspect
            self.minZoom = minZoom
            self.maxZoom = maxZoom
        }

        /// FOV vertical (lente rectilínea): tan(v/2) = tan(h/2) / aspect.
        public var verticalFOV: Double {
            LensMath.deg(2.0 * atan(tan(LensMath.rad(horizontalFOV) / 2.0) / aspect))
        }
    }

    /// Resultado de encajar un encuadre objetivo en una cámara del móvil.
    public struct ViewfinderSolution: Equatable {
        public var lensID: String
        /// Valor para `AVCaptureDevice.videoZoomFactor` (ya limitado a min/max).
        public var zoomFactor: Double
        /// Tamaño del recuadro de la cámara simulada como fracción del preview (0...1+).
        /// Si > 1 en algún eje, el encuadre es más ancho que lo que el móvil puede ver.
        public var frameWidthFraction: Double
        public var frameHeightFraction: Double
        /// El objetivo es más ancho que el móvil incluso a zoom mínimo.
        public var isOutOfRange: Bool
        /// Haría falta más zoom del disponible (el recuadro se dibuja más pequeño).
        public var exceedsMaxZoom: Bool
    }

    /// Calcula zoom y recuadro para que el encuadre objetivo (H x V, grados)
    /// quepa ENTERO dentro del preview del móvil y lo ocupe al máximo.
    /// zoom = min( tan(phoneH/2)/tan(targetH/2), tan(phoneV/2)/tan(targetV/2) )
    public static func solve(targetHorizontalFOV tH: Double, targetVerticalFOV tV: Double, on lens: PhoneLens) -> ViewfinderSolution {
        let pH = tan(rad(lens.horizontalFOV) / 2.0)
        let pV = pH / lens.aspect
        let th = tan(rad(tH) / 2.0)
        let tv = tan(rad(tV) / 2.0)
        let idealZoom = min(pH / th, pV / tv)
        let zoom = min(max(idealZoom, lens.minZoom), lens.maxZoom)
        return ViewfinderSolution(
            lensID: lens.id,
            zoomFactor: zoom,
            frameWidthFraction: th * zoom / pH,
            frameHeightFraction: tv * zoom / pV,
            isOutOfRange: idealZoom < lens.minZoom - 1e-9,
            exceedsMaxZoom: idealZoom > lens.maxZoom + 1e-9
        )
    }

    /// Elige la cámara física con el campo MÁS ESTRECHO que aún contiene el
    /// encuadre a su zoom mínimo (menos zoom digital = más calidad). Si ninguna
    /// lo contiene, devuelve la más ancha marcada como fuera de rango.
    public static func chooseLens(targetHorizontalFOV tH: Double, targetVerticalFOV tV: Double, lenses: [PhoneLens]) -> ViewfinderSolution? {
        let solutions = lenses.map { solve(targetHorizontalFOV: tH, targetVerticalFOV: tV, on: $0) }
        let fitting = zip(lenses, solutions).filter { !$0.1.isOutOfRange }
        if let best = fitting.min(by: { $0.0.horizontalFOV < $1.0.horizontalFOV }) {
            return best.1
        }
        return zip(lenses, solutions).max(by: { $0.0.horizontalFOV < $1.0.horizontalFOV })?.1
    }

    // MARK: - Máscara de aspect ratio de entrega

    /// Tamaño (fracciones 0...1 del recuadro de cámara) del área de entrega
    /// `deliveryAspect` centrada dentro de una imagen de aspecto `captureAspect`.
    public static func deliveryFraction(captureAspect: Double, deliveryAspect: Double) -> (width: Double, height: Double) {
        precondition(captureAspect > 0 && deliveryAspect > 0)
        if deliveryAspect >= captureAspect {
            return (1.0, captureAspect / deliveryAspect)   // letterbox (bandas arriba/abajo)
        } else {
            return (deliveryAspect / captureAspect, 1.0)   // pillarbox (bandas laterales)
        }
    }

    /// ¿El círculo de imagen del objetivo cubre la diagonal del área usada? (0 = desconocido)
    public static func vignettes(imageCircleMM: Double, widthMM: Double, heightMM: Double) -> Bool {
        imageCircleMM > 0 && diagonal(widthMM: widthMM, heightMM: heightMM) > imageCircleMM + 0.05
    }
}
