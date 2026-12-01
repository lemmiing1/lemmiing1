import AVFoundation
import CoreMedia
import UIKit

/// Envoltorio de AVCaptureSession para el visor.
///
/// Estrategia de lente: se usa el dispositivo VIRTUAL más completo disponible
/// (triple > dual wide > dual > wide). Con un dispositivo virtual, `videoZoomFactor`
/// es relativo a la cámara MÁS ANCHA (la ultra gran angular a 1.0) y el sistema cambia
/// de cámara física sola en `virtualDeviceSwitchOverVideoZoomFactors`. Así basta con
/// calcular zoom = tan(fovBase/2) / tan(fovObjetivo/2) (ver LensMath.solve).
/// TODO MVP: validar en cada modelo que `activeFormat.videoFieldOfView` del dispositivo
/// virtual corresponde a la ultra GA y calibrar con tabla medida (como hace Mark II).
final class ViewfinderCamera: NSObject, ObservableObject {
    enum State: Equatable { case idle, unauthorized, running, failed(String) }

    @Published private(set) var state: State = .idle
    /// Descripción de la cámara del móvil para LensMath (nil hasta configurar).
    @Published private(set) var phoneLens: LensMath.PhoneLens?
    @Published private(set) var deviceName: String = ""

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "viewfinder.session")
    private let photoOutput = AVCapturePhotoOutput()
    private var device: AVCaptureDevice?
    /// Copia del dispositivo para uso en el hilo principal (rotación).
    private var mainThreadDevice: AVCaptureDevice?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var pendingCaptures: [Int64: (Result<Data, Error>) -> Void] = [:]
    private let pendingLock = NSLock()

    enum CaptureError: LocalizedError {
        case noData
        var errorDescription: String? { "La cámara no devolvió datos de imagen" }
    }

    // MARK: - Arranque

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            sessionQueue.async { self.configureAndRun() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    self.sessionQueue.async { self.configureAndRun() }
                } else {
                    DispatchQueue.main.async { self.state = .unauthorized }
                }
            }
        default:
            state = .unauthorized
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func bestBackDevice() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera,
                                                   .builtInDualCamera, .builtInWideAngleCamera]
        for type in types {
            if let d = AVCaptureDevice.default(type, for: .video, position: .back) { return d }
        }
        return nil
    }

    private func configureAndRun() {
        guard !session.isRunning else { return }
        // Ya configurada (p. ej. al volver de segundo plano): solo rearrancar.
        if device != nil {
            session.startRunning()
            DispatchQueue.main.async { self.state = .running }
            return
        }
        guard let device = bestBackDevice() else {
            DispatchQueue.main.async { self.state = .failed("No hay cámara trasera disponible") }
            return
        }
        session.beginConfiguration()
        // .photo = formato 4:3 a sensor completo: máximo campo vertical disponible y
        // mismo encuadre en preview y foto.
        session.sessionPreset = .photo
        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input), session.canAddOutput(photoOutput) else {
                throw NSError(domain: "Viewfinder", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "No se pudo configurar la sesión"])
            }
            session.addInput(input)
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .balanced
        } catch {
            session.commitConfiguration()
            DispatchQueue.main.async { self.state = .failed(error.localizedDescription) }
            return
        }
        session.commitConfiguration()
        self.device = device

        let format = device.activeFormat
        let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let aspect = Double(max(dims.width, dims.height)) / Double(min(dims.width, dims.height))
        // Tope de zoom razonable: más allá, el recorte digital ya no sirve para encuadrar.
        let maxZoom = min(Double(device.maxAvailableVideoZoomFactor), Double(format.videoMaxZoomFactor), 60.0)
        let lens = LensMath.PhoneLens(id: device.deviceType.rawValue,
                                      horizontalFOV: Double(format.videoFieldOfView),
                                      aspect: aspect,
                                      minZoom: Double(device.minAvailableVideoZoomFactor),
                                      maxZoom: maxZoom)
        session.startRunning()
        DispatchQueue.main.async {
            self.mainThreadDevice = device
            self.phoneLens = lens
            self.deviceName = device.localizedName
            self.state = .running
            self.setupRotationIfPossible()
        }
    }

    // MARK: - Preview y rotación (iOS 17: RotationCoordinator)

    /// Llamar en el hilo principal cuando exista la capa de preview.
    func attachPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        setupRotationIfPossible()
    }

    /// Hilo principal. Necesita dispositivo configurado Y capa; se llama desde ambos lados.
    private func setupRotationIfPossible() {
        guard let device = mainThreadDevice, let layer = previewLayer, rotationCoordinator == nil else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview,
                                                  options: [.initial, .new]) { [weak layer] coord, _ in
            let angle = coord.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async {
                if let connection = layer?.connection, connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
            }
        }
    }

    // MARK: - Zoom

    func setZoom(_ factor: Double) {
        sessionQueue.async {
            guard let device = self.device else { return }
            let clamped = min(max(CGFloat(factor), device.minAvailableVideoZoomFactor),
                              min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor))
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
            } catch {
                DispatchQueue.main.async { self.state = .failed("No se pudo aplicar el zoom") }
            }
        }
    }

    // MARK: - Captura

    /// Captura una foto JPEG con el mismo zoom/encuadre que el preview.
    /// `completion` se llama en el hilo principal con los bytes originales.
    func capturePhoto(completion: @escaping (Result<Data, Error>) -> Void) {
        let captureAngle = rotationCoordinator?.videoRotationAngleForHorizonLevelCapture
        sessionQueue.async {
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            if let angle = captureAngle, let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            self.pendingLock.lock()
            self.pendingCaptures[settings.uniqueID] = completion
            self.pendingLock.unlock()
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
}

extension ViewfinderCamera: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let id = photo.resolvedSettings.uniqueID
        pendingLock.lock()
        let completion = pendingCaptures.removeValue(forKey: id)
        pendingLock.unlock()
        let result: Result<Data, Error>
        if let error {
            result = .failure(error)
        } else if let data = photo.fileDataRepresentation() {
            result = .success(data)
        } else {
            result = .failure(CaptureError.noData)
        }
        DispatchQueue.main.async { completion?(result) }
    }
}
