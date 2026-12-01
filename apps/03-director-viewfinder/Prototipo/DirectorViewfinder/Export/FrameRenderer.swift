import UIKit

/// Genera la imagen "encuadrada": recorte al rectángulo de la cámara simulada y
/// máscara semitransparente del aspect ratio de entrega (estilo storyboard).
enum FrameRenderer {

    /// - Parameters:
    ///   - data: bytes originales (JPEG) de AVCapturePhotoOutput.
    ///   - frameWidthFraction/HeightFraction: de LensMath.ViewfinderSolution (pueden ser > 1).
    ///   - captureAspect: aspecto desanamorfizado del modo (FieldOfView.desqueezedAspect).
    ///   - deliveryAspect: nil = sin máscara.
    static func framedJPEG(from data: Data,
                           frameWidthFraction fw: Double,
                           frameHeightFraction fh: Double,
                           captureAspect: Double,
                           deliveryAspect: Double?,
                           maxDimension: CGFloat = 2400,
                           quality: CGFloat = 0.85) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        // `size` ya tiene en cuenta la orientación EXIF; draw(in:) también.
        let full = image.size
        let crop = CGSize(width: full.width * CGFloat(min(fw, 1)), height: full.height * CGFloat(min(fh, 1)))
        guard crop.width > 1, crop.height > 1 else { return nil }
        let k = min(1, maxDimension / max(crop.width, crop.height))
        let out = CGSize(width: (crop.width * k).rounded(), height: (crop.height * k).rounded())

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: out, format: format)
        let rendered = renderer.image { _ in
            // Dibujar la imagen completa desplazada para que quede centrado el recorte.
            let drawRect = CGRect(x: -(full.width - crop.width) / 2 * k,
                                  y: -(full.height - crop.height) / 2 * k,
                                  width: full.width * k, height: full.height * k)
            image.draw(in: drawRect)

            // Rectángulo de cámara en coordenadas de salida (puede salirse si está fuera de rango).
            let camW = full.width * CGFloat(fw) * k
            let camH = full.height * CGFloat(fh) * k
            let camRect = CGRect(x: (out.width - camW) / 2, y: (out.height - camH) / 2, width: camW, height: camH)

            guard let deliveryAspect else { return }
            let frac = LensMath.deliveryFraction(captureAspect: captureAspect, deliveryAspect: deliveryAspect)
            let dW = camRect.width * CGFloat(frac.width)
            let dH = camRect.height * CGFloat(frac.height)
            let dRect = CGRect(x: camRect.midX - dW / 2, y: camRect.midY - dH / 2, width: dW, height: dH)

            let mask = UIBezierPath(rect: CGRect(origin: .zero, size: out))
            mask.append(UIBezierPath(rect: dRect))
            mask.usesEvenOddFillRule = true
            UIColor.black.withAlphaComponent(0.6).setFill()
            mask.fill()

            let line = UIBezierPath(rect: dRect)
            line.lineWidth = max(2, out.width / 600)
            UIColor.white.withAlphaComponent(0.9).setStroke()
            line.stroke()
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}
