import Foundation
import AVFoundation
import CoreImage
import ImageIO

/// Estado de captura que el modo cámara reporta al monitor.
struct NodeCaptureState: Equatable {
    var isRunning = false
    var isRecording = false
    var recordingSeconds: Int?
    var iso: Int?
    var whiteBalanceKelvin: Int?
    var lastError: String?
    var lastFileName: String?
}

/// Modo "cámara" del iPhone: AVCaptureSession + grabación con AVAssetWriter + preview JPEG.
/// Todo el estado mutable vive en `queue` (cola serie); la UI lee con `snapshot()`.
///
/// Decisiones del prototipo:
///  - Grabación con AVAssetWriter desde AVCaptureVideoDataOutput (así el mismo flujo sirve para preview y REC).
///  - Preview = JPEG ~480 px a ~12 fps por Multipeer. MVP: H.264/HEVC con VTCompressionSession.
///  - Sin audio ni rotación (se asume iPhone en horizontal, típico en trípode).
final class CameraNodeController: NSObject {
    let captureSession = AVCaptureSession()

    /// Se invoca en la cola de vídeo con cada JPEG de preview (asignar con `setPreviewHandler`).
    private var onPreviewJPEG: (@Sendable (Data) -> Void)?
    var previewMaxWidth: CGFloat = 480
    var previewFPS: Double = 12

    private let queue = DispatchQueue(label: "camera-node.video")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let ciContext = CIContext()
    private var device: AVCaptureDevice?
    private var isConfigured = false
    private var state = NodeCaptureState()

    private var writer: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var writerSessionStarted = false
    private var recordingStartedAt: Date?
    private var lastPreviewTime = CMTime.invalid

    // MARK: - API pública (thread-safe)

    func start() {
        queue.async { [self] in
            do {
                if !isConfigured { try configure() }
                if !captureSession.isRunning { captureSession.startRunning() }
                state.isRunning = captureSession.isRunning
            } catch {
                state.lastError = error.localizedDescription
            }
        }
    }

    func stop() {
        queue.async { [self] in
            stopRecordingOnQueue()
            captureSession.stopRunning()
            state.isRunning = false
        }
    }

    func setPreviewHandler(_ handler: (@Sendable (Data) -> Void)?) {
        queue.async { [self] in onPreviewJPEG = handler }
    }

    func perform(_ command: PeerCommand, completion: (@Sendable () -> Void)? = nil) {
        queue.async { [self] in
            switch command {
            case .startRecording: startRecordingOnQueue()
            case .stopRecording: stopRecordingOnQueue()
            case .setISO(let iso): setISOOnQueue(Float(iso))
            case .setWhiteBalance(let kelvin): setWhiteBalanceOnQueue(Float(kelvin))
            case .requestStatus: break
            }
            completion?()
        }
    }

    func snapshot() -> NodeCaptureState {
        queue.sync { [self] in
            var s = state
            if let start = recordingStartedAt { s.recordingSeconds = Int(Date().timeIntervalSince(start)) }
            if let device {
                s.iso = Int(device.iso.rounded())
                let tt = device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains)
                s.whiteBalanceKelvin = Int(tt.temperature.rounded())
            }
            return s
        }
    }

    // MARK: - Configuración

    private func configure() throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraDriverError.unsupported("Sin cámara trasera")
        }
        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }

        if captureSession.canSetSessionPreset(.hd1920x1080) {
            captureSession.sessionPreset = .hd1920x1080
        }
        let input = try AVCaptureDeviceInput(device: camera)
        guard captureSession.canAddInput(input) else { throw CameraDriverError.unsupported("Entrada de cámara") }
        captureSession.addInput(input)

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        guard captureSession.canAddOutput(videoOutput) else { throw CameraDriverError.unsupported("Salida de vídeo") }
        captureSession.addOutput(videoOutput)

        device = camera
        isConfigured = true
    }

    // MARK: - Grabación (siempre en `queue`)

    private func startRecordingOnQueue() {
        guard writer == nil else { return }
        let url = Self.newMovieURL()
        do {
            let newWriter = try AVAssetWriter(outputURL: url, fileType: .mov)
            let settings = videoOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            guard newWriter.canAdd(input) else { throw CameraDriverError.unsupported("Entrada del writer") }
            newWriter.add(input)
            guard newWriter.startWriting() else {
                throw newWriter.error ?? CameraDriverError.unsupported("No se pudo iniciar la escritura")
            }
            writer = newWriter
            writerInput = input
            writerSessionStarted = false
            recordingStartedAt = Date()
            state.isRecording = true
            state.lastError = nil
            state.lastFileName = url.lastPathComponent
        } catch {
            state.lastError = error.localizedDescription
        }
    }

    private func stopRecordingOnQueue() {
        guard let currentWriter = writer, let input = writerInput else { return }
        writer = nil
        writerInput = nil
        recordingStartedAt = nil
        state.isRecording = false
        if writerSessionStarted {
            input.markAsFinished()
            currentWriter.finishWriting {
                // El .mov queda en Documents (visible en la app Archivos).
            }
        } else {
            currentWriter.cancelWriting()
        }
        writerSessionStarted = false
    }

    private static func newMovieURL() -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "CAM-\(formatter.string(from: Date())).mov"
        return URL.documentsDirectory.appendingPathComponent(name)
    }

    // MARK: - Ajustes manuales

    private func setISOOnQueue(_ iso: Float) {
        guard let device, device.isExposureModeSupported(.custom) else { return }
        do {
            try device.lockForConfiguration()
            let clamped = min(max(iso, device.activeFormat.minISO), device.activeFormat.maxISO)
            device.setExposureModeCustom(duration: AVCaptureDevice.currentExposureDuration,
                                         iso: clamped, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {
            state.lastError = error.localizedDescription
        }
    }

    private func setWhiteBalanceOnQueue(_ kelvin: Float) {
        guard let device, device.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return }
        let target = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: kelvin, tint: 0)
        var gains = device.deviceWhiteBalanceGains(for: target)
        let maxGain = device.maxWhiteBalanceGain
        gains.redGain = min(max(gains.redGain, 1), maxGain)
        gains.greenGain = min(max(gains.greenGain, 1), maxGain)
        gains.blueGain = min(max(gains.blueGain, 1), maxGain)
        do {
            try device.lockForConfiguration()
            device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {
            state.lastError = error.localizedDescription
        }
    }
}

// MARK: - Frames de vídeo

extension CameraNodeController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        // 1) Grabación
        if let writer, let writerInput {
            if !writerSessionStarted {
                writer.startSession(atSourceTime: pts)
                writerSessionStarted = true
            }
            if writerInput.isReadyForMoreMediaData {
                writerInput.append(sampleBuffer)
            }
        }

        // 2) Preview JPEG limitada a `previewFPS`
        guard let onPreviewJPEG else { return }
        if lastPreviewTime.isValid,
           CMTimeGetSeconds(CMTimeSubtract(pts, lastPreviewTime)) < 1.0 / previewFPS {
            return
        }
        lastPreviewTime = pts
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: pixelBuffer)
        let scale = previewMaxWidth / image.extent.width
        if scale < 1 {
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let qualityKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        if let jpeg = ciContext.jpegRepresentation(of: image,
                                                   colorSpace: CGColorSpaceCreateDeviceRGB(),
                                                   options: [qualityKey: 0.45]) {
            onPreviewJPEG(jpeg)
        }
    }
}
