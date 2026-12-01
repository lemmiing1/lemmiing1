import SwiftUI
import AVFoundation
import UIKit

/// Pantalla del iPhone en modo CÁMARA: visor a pantalla completa, estado y REC local.
@MainActor
struct CameraNodeView: View {
    let onExit: () -> Void
    @State private var model = CameraNodeModel()

    var body: some View {
        ZStack {
            CameraPreviewView(session: model.controller.captureSession)
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        model.stop()
                        onExit()
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.title)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(model.monitors.isEmpty ? "Esperando monitor…" : "Monitor: \(model.monitors.joined(separator: ", "))")
                            .font(.caption.bold())
                        if let iso = model.captureState.iso, let wb = model.captureState.whiteBalanceKelvin {
                            Text("ISO \(iso) · \(wb)K")
                                .font(.caption.monospacedDigit())
                        }
                        if let error = model.captureState.lastError {
                            Text(error).font(.caption2).foregroundStyle(.yellow)
                        }
                    }
                    .padding(8)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                }
                .padding()

                Spacer()

                if model.permissionDenied {
                    Text("Sin permiso de cámara. Actívalo en Ajustes.")
                        .padding()
                        .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    model.toggleLocalRecording()
                } label: {
                    ZStack {
                        Circle().stroke(Color.white, lineWidth: 4).frame(width: 76, height: 76)
                        if model.captureState.isRecording {
                            RoundedRectangle(cornerRadius: 6).fill(Color.red).frame(width: 32, height: 32)
                        } else {
                            Circle().fill(Color.red).frame(width: 62, height: 62)
                        }
                    }
                }
                .accessibilityLabel(model.captureState.isRecording ? "Parar grabación" : "Grabar")

                if model.captureState.isRecording {
                    Text(CameraTileView.timecode(model.captureState.recordingSeconds))
                        .font(.headline.monospacedDigit())
                        .padding(.top, 4)
                }
            }
            .padding(.bottom, 24)
        }
        .task { await model.start() }
        .onDisappear { model.stop() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }
}

/// Visor nativo con AVCaptureVideoPreviewLayer.
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer {
            // layerClass garantiza el tipo.
            layer as! AVCaptureVideoPreviewLayer
        }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}
}
