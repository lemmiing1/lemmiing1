import AVFoundation
import SwiftUI
import UIKit

/// UIView cuya capa es directamente un AVCaptureVideoPreviewLayer.
final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

/// Preview de cámara. Usa `.resizeAspect` (NO fill) para que el campo completo del
/// móvil sea visible y las frame lines se calculen sobre el rectángulo real de vídeo.
struct CameraPreviewView: UIViewRepresentable {
    let camera: ViewfinderCamera

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.backgroundColor = .black
        view.previewLayer.session = camera.session
        view.previewLayer.videoGravity = .resizeAspect
        camera.attachPreviewLayer(view.previewLayer)
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}
}
