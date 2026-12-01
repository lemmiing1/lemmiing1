import SwiftUI

/// Dibuja sobre el preview: recuadro de la cámara simulada (sensor/modo) y la
/// máscara del aspect ratio de entrega. Todo en coordenadas del rectángulo de vídeo.
struct FrameLinesOverlay: View {
    /// Rectángulo donde AVCaptureVideoPreviewLayer (.resizeAspect) pinta el vídeo.
    let videoRect: CGRect
    let solution: LensMath.ViewfinderSolution
    let captureAspect: Double
    let deliveryAspect: Double?

    var cameraRect: CGRect {
        let w = videoRect.width * solution.frameWidthFraction
        let h = videoRect.height * solution.frameHeightFraction
        return CGRect(x: videoRect.midX - w / 2, y: videoRect.midY - h / 2, width: w, height: h)
    }

    var deliveryRect: CGRect {
        guard let deliveryAspect else { return cameraRect }
        let f = LensMath.deliveryFraction(captureAspect: captureAspect, deliveryAspect: deliveryAspect)
        let cam = cameraRect
        let w = cam.width * f.width, h = cam.height * f.height
        return CGRect(x: cam.midX - w / 2, y: cam.midY - h / 2, width: w, height: h)
    }

    var body: some View {
        GeometryReader { geo in
            let full = CGRect(origin: .zero, size: geo.size)
            ZStack {
                // Fuera del sensor simulado: oscuro.
                Path { p in p.addRect(full); p.addRect(cameraRect) }
                    .fill(Color.black.opacity(0.65), style: FillStyle(eoFill: true))
                // Entre sensor y área de entrega: semioscuro.
                if deliveryAspect != nil {
                    Path { p in p.addRect(cameraRect); p.addRect(deliveryRect) }
                        .fill(Color.black.opacity(0.4), style: FillStyle(eoFill: true))
                    Path { p in p.addRect(deliveryRect) }
                        .stroke(Color.white, lineWidth: 1.5)
                }
                Path { p in p.addRect(cameraRect) }
                    .stroke(solution.isOutOfRange ? Color.red : Color.yellow.opacity(0.9),
                            style: StrokeStyle(lineWidth: 1, dash: deliveryAspect == nil ? [] : [6, 4]))
                // Cruz central.
                Path { p in
                    p.move(to: CGPoint(x: videoRect.midX - 10, y: videoRect.midY))
                    p.addLine(to: CGPoint(x: videoRect.midX + 10, y: videoRect.midY))
                    p.move(to: CGPoint(x: videoRect.midX, y: videoRect.midY - 10))
                    p.addLine(to: CGPoint(x: videoRect.midX, y: videoRect.midY + 10))
                }
                .stroke(Color.white.opacity(0.7), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
    }
}
