import CoreImage
import CoreImage.CIFilterBuiltins
import CoreML
import UIKit
import Vision

/// Backend on-device: cadena clásica de Core Image para "day-for-night". Coste 0, ~decenas de ms.
final class CoreImageNightSimulator: NightSimulator {
    let displayName = "Rápido (en el dispositivo)"
    let isOnDevice = true
    let estimatedCostPerImageUSD = 0.0

    /// Opcional: segmentador de cielo Core ML (si no hay modelo empaquetado, se usa un degradado).
    var skySegmenter: SkySegmenter? = CoreMLSkySegmenter()

    private let context = CIContext(options: [.cacheIntermediates: false])

    func simulateNight(_ input: NightInput, look: NightLook) async throws -> UIImage {
        guard let cg = input.image.cgImage else { throw NightSimulatorError.invalidInput }
        let base = CIImage(cgImage: cg)
        let sky = input.skyMask ?? skySegmenter?.skyMask(for: base)
        let output = render(base, depth: input.depth, skyMask: sky, look: look)
        guard let out = context.createCGImage(output, from: base.extent) else {
            throw NightSimulatorError.renderFailed
        }
        return UIImage(cgImage: out)
    }

    /// Cadena de filtros. Público para poder reutilizarlo en vídeo (AVVideoComposition) en el MVP.
    func render(_ image: CIImage, depth: CIImage?, skyMask: CIImage?, look: NightLook) -> CIImage {
        let extent = image.extent
        var img = image

        // 1. Subexposición global (CIExposureAdjust)
        let exposure = CIFilter.exposureAdjust()
        exposure.inputImage = img
        exposure.ev = Float(look.exposureEV)
        img = exposure.outputImage ?? img

        // 2. "Balance tungsteno" (CITemperatureAndTint): neutral = luz supuesta de la escena,
        //    targetNeutral = 6500 K. TODO dispositivo: verificar visualmente el sentido del ajuste.
        let wb = CIFilter.temperatureAndTint()
        wb.inputImage = img
        wb.neutral = CIVector(x: CGFloat(look.tungstenBalanceKelvin), y: 0)
        wb.targetNeutral = CIVector(x: 6500, y: 0)
        img = wb.outputImage ?? img

        // 3. Purkinje / luz de luna (CIColorMatrix): baja rojos, empuja azul-verde. Determinista.
        let t = CGFloat(look.moonTint)
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = img
        matrix.rVector = CIVector(x: 1 - 0.35 * t, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: 1 - 0.10 * t, z: 0.05 * t, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0.15 * t, z: 1 + 0.15 * t, w: 0)
        matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        matrix.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        img = matrix.outputImage ?? img

        // 4. Desaturación + contraste (CIColorControls)
        let controls = CIFilter.colorControls()
        controls.inputImage = img
        controls.saturation = Float(look.saturation)
        controls.contrast = Float(look.contrast)
        controls.brightness = 0
        img = controls.outputImage ?? img

        // 5. Cielo: máscara de segmentación o degradado superior (como un ND degradado en rodaje)
        let sky = skyMask ?? Self.gradientSkyMask(extent: extent)
        if look.skyDarkening > 0 {
            let darker = CIFilter.exposureAdjust()
            darker.inputImage = img
            darker.ev = Float(-2.5 * look.skyDarkening)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = darker.outputImage    // donde la máscara es blanca (cielo)
            blend.backgroundImage = img
            blend.maskImage = sky
            img = blend.outputImage ?? img
        }

        // 6. Atenuación con la distancia (LiDAR): lo cercano conserva luz, lo lejano se hunde.
        if let depth, look.depthFalloff > 0, let near = Self.nearMask(fromDepthMeters: depth, fitting: extent) {
            let darker = CIFilter.exposureAdjust()
            darker.inputImage = img
            darker.ev = Float(-2.0 * look.depthFalloff)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = img                    // cerca (máscara blanca)
            blend.backgroundImage = darker.outputImage // lejos
            blend.maskImage = near
            img = blend.outputImage ?? img
        }

        // 7. Estrellas (solo con buena máscara de cielo): ruido umbralizado × cielo, suma aditiva
        if look.addStars {
            let random = CIFilter.randomGenerator().outputImage?.cropped(to: extent)
            let threshold = CIFilter.colorMatrix()
            threshold.inputImage = random
            threshold.rVector = CIVector(x: 400, y: 0, z: 0, w: 0)
            threshold.gVector = CIVector(x: 400, y: 0, z: 0, w: 0)
            threshold.bVector = CIVector(x: 400, y: 0, z: 0, w: 0)
            threshold.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            threshold.biasVector = CIVector(x: -399, y: -399, z: -399, w: 1) // solo el 0.25 % supera 0
            let clamp = CIFilter.colorClamp()
            clamp.inputImage = threshold.outputImage
            clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
            clamp.maxComponents = CIVector(x: 0.8, y: 0.8, z: 0.9, w: 1)
            let masked = CIFilter.multiplyCompositing()
            masked.inputImage = clamp.outputImage
            masked.backgroundImage = sky
            let add = CIFilter.additionCompositing()
            add.inputImage = masked.outputImage
            add.backgroundImage = img
            img = add.outputImage?.cropped(to: extent) ?? img
        }

        // 8. Viñeta (CIVignette)
        let vignette = CIFilter.vignette()
        vignette.inputImage = img
        vignette.intensity = Float(look.vignette)
        vignette.radius = 1.5
        img = vignette.outputImage ?? img

        // 9. Grano: ruido gris en luz suave, mezclado con CIDissolveTransition
        if look.grain > 0, let random = CIFilter.randomGenerator().outputImage?.cropped(to: extent) {
            let gray = CIFilter.colorMatrix()
            gray.inputImage = random
            gray.rVector = CIVector(x: 1, y: 0, z: 0, w: 0)
            gray.gVector = CIVector(x: 1, y: 0, z: 0, w: 0)
            gray.bVector = CIVector(x: 1, y: 0, z: 0, w: 0)
            gray.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            gray.biasVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            let soft = CIFilter.softLightBlendMode()
            soft.inputImage = gray.outputImage
            soft.backgroundImage = img
            let dissolve = CIFilter.dissolveTransition()
            dissolve.inputImage = img
            dissolve.targetImage = soft.outputImage
            dissolve.time = Float(look.grain * 0.5)
            img = dissolve.outputImage ?? img
        }

        return img.cropped(to: extent)
    }

    // MARK: Máscaras

    /// Degradado: blanco arriba (cielo) → negro al 45 % de la altura. Coordenadas CI: origen abajo-izquierda.
    static func gradientSkyMask(extent: CGRect) -> CIImage {
        let g = CIFilter.linearGradient()
        g.point0 = CGPoint(x: extent.midX, y: extent.maxY)
        g.point1 = CGPoint(x: extent.midX, y: extent.maxY - extent.height * 0.45)
        g.color0 = CIColor(red: 1, green: 1, blue: 1)
        g.color1 = CIColor(red: 0, green: 0, blue: 0)
        return (g.outputImage ?? CIImage(color: .black)).cropped(to: extent)
    }

    /// Profundidad (m, canal R) → máscara "cercanía": 1 a 0 m, 0 a partir de 12 m; escalada al encuadre.
    static func nearMask(fromDepthMeters depth: CIImage, fitting extent: CGRect, maxMeters: CGFloat = 12) -> CIImage? {
        let k = -1 / maxMeters
        let m = CIFilter.colorMatrix()
        m.inputImage = depth.transformed(by: CGAffineTransform(translationX: -depth.extent.minX, y: -depth.extent.minY))
        m.rVector = CIVector(x: k, y: 0, z: 0, w: 0)
        m.gVector = CIVector(x: k, y: 0, z: 0, w: 0)
        m.bVector = CIVector(x: k, y: 0, z: 0, w: 0)
        m.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        m.biasVector = CIVector(x: 1, y: 1, z: 1, w: 1)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = m.outputImage
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 1)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        guard let mask = clamp.outputImage, depth.extent.width > 0, depth.extent.height > 0 else { return nil }
        let sx = extent.width / depth.extent.width
        let sy = extent.height / depth.extent.height
        return mask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
    }
}

/// Segmentador de cielo con Core ML + Vision. Devuelve nil si no se ha añadido el modelo al bundle.
/// Candidato: U²-Net-small de cielo (MIT, ~2.5 MB, entrada 384×384, salida mapa de probabilidad),
/// p. ej. huggingface.co/twistlabs/fotometis-sky. Renombrar a SkySegmentation.mlmodel y añadir al target.
final class CoreMLSkySegmenter: SkySegmenter {
    private let model: VNCoreMLModel

    init?(modelName: String = "SkySegmentation") {
        guard let url = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc"),
              let mlModel = try? MLModel(contentsOf: url),
              let vnModel = try? VNCoreMLModel(for: mlModel) else { return nil }
        model = vnModel
    }

    func skyMask(for image: CIImage) -> CIImage? {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do { try handler.perform([request]) } catch { return nil }
        // Requiere un modelo cuya salida sea de tipo imagen (VNPixelBufferObservation).
        guard let observation = request.results?.first as? VNPixelBufferObservation else { return nil }
        let raw = CIImage(cvPixelBuffer: observation.pixelBuffer)
        // Un solo canal → gris (CIBlendWithMask lee el canal verde)
        let gray = CIFilter.colorMatrix()
        gray.inputImage = raw
        gray.rVector = CIVector(x: 1, y: 0, z: 0, w: 0)
        gray.gVector = CIVector(x: 1, y: 0, z: 0, w: 0)
        gray.bVector = CIVector(x: 1, y: 0, z: 0, w: 0)
        gray.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        gray.biasVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        guard let mask = gray.outputImage, raw.extent.width > 0, raw.extent.height > 0 else { return nil }
        let sx = image.extent.width / raw.extent.width
        let sy = image.extent.height / raw.extent.height
        return mask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY))
            .cropped(to: image.extent)
    }
}
