import Foundation
import CoreGraphics

/// Driver GoPro (Open GoPro). Dos transportes:
///  - `.http`: API HTTP (modo AP 10.5.5.9:8080 o COHN https). Estado completo por sondeo.
///  - `.ble`:  solo REC on/off por Bluetooth (permite varias GoPro a la vez sin Wi-Fi).
///
/// Endpoints usados (spec Open GoPro HTTP):
///  GET /gopro/camera/state          -> {"status": {...}, "settings": {...}}
///  GET /gopro/camera/shutter/start  -> empieza a grabar
///  GET /gopro/camera/shutter/stop   -> para
///  GET /gopro/camera/keep_alive     -> mantiene viva la conexión
///
/// Live view: la preview de GoPro es H.264 en MPEG-TS por UDP (puerto 8554, `/gopro/camera/stream/start`).
/// No implementado en el prototipo (requiere demux TS + VideoToolbox). Ver INFORME.md §4.
@MainActor
final class GoProDriver: CameraDriver {
    enum Transport {
        case http(GoProHTTPClient)
        case ble(peripheralID: UUID, controller: GoProBLEController)
    }

    /// IDs de estado de la spec Open GoPro (verificar contra la versión de firmware objetivo).
    private enum StatusID {
        static let busy = 8
        static let encoding = 10
        static let videoProgressSeconds = 13
        static let remainingVideoSeconds = 35
        static let remainingSpaceKB = 54
        static let internalBatteryPercent = 70
    }

    let id = UUID()
    let displayName: String
    let brand: CameraBrand = .gopro
    let capabilities: CameraCapabilities

    var statusUpdates: AsyncStream<CameraStatus> { statusChannel.stream }
    var previewUpdates: AsyncStream<CGImage> { previewChannel.stream }

    private let transport: Transport
    private let statusChannel = EventChannel<CameraStatus>()
    private let previewChannel = EventChannel<CGImage>()
    private var status = CameraStatus()
    private var pollTask: Task<Void, Never>?

    init(name: String, transport: Transport) {
        self.displayName = name
        self.transport = transport
        switch transport {
        case .http:
            // ISO/WB en GoPro son "settings" con IDs propios (/gopro/camera/setting?setting=X&option=Y): pendiente.
            capabilities = CameraCapabilities(record: true, liveView: false, iso: false,
                                              whiteBalance: false, battery: true, storage: true)
        case .ble:
            capabilities = CameraCapabilities(record: true)
        }
    }

    func connect() async throws {
        status.connection = .connecting
        publish()
        do {
            switch transport {
            case .http(let client):
                let data = try await client.get("/gopro/camera/state")
                apply(stateJSON: data)
                status.connection = .connected
                status.lastError = nil
                publish()
                startPolling(client)
            case .ble(let peripheralID, let controller):
                try await controller.connect(peripheralID)
                status.connection = .connected
                status.lastError = nil
                publish()
            }
        } catch {
            status.connection = .failed
            status.lastError = error.localizedDescription
            publish()
            throw error
        }
    }

    func disconnect() async {
        pollTask?.cancel()
        pollTask = nil
        if case .ble(let peripheralID, let controller) = transport {
            controller.disconnect(peripheralID)
        }
        status.connection = .disconnected
        publish()
    }

    var blePeripheralID: UUID? {
        if case .ble(let peripheralID, _) = transport { return peripheralID }
        return nil
    }

    func markDisconnected() {
        pollTask?.cancel()
        pollTask = nil
        status.connection = .disconnected
        status.isRecording = false
        publish()
    }

    func startRecording() async throws { try await setShutter(true) }
    func stopRecording() async throws { try await setShutter(false) }

    func apply(_ setting: CameraSetting) async throws {
        throw CameraDriverError.notImplemented("ISO/WB en GoPro (mapear settings Protune)")
    }

    // MARK: - Privado

    private func setShutter(_ on: Bool) async throws {
        guard status.connection == .connected else { throw CameraDriverError.notConnected }
        switch transport {
        case .http(let client):
            _ = try await client.get(on ? "/gopro/camera/shutter/start" : "/gopro/camera/shutter/stop")
        case .ble(let peripheralID, let controller):
            try controller.setShutter(on, for: peripheralID)
            // Sin lectura de estado por BLE en el prototipo: estado optimista.
            status.isRecording = on
            publish()
        }
    }

    private func startPolling(_ client: GoProHTTPClient) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                do {
                    let data = try await client.get("/gopro/camera/state")
                    self?.apply(stateJSON: data)
                    if tick % 3 == 0 {
                        _ = try? await client.get("/gopro/camera/keep_alive")
                    }
                } catch {
                    self?.markTransientError(error)
                }
                tick += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func apply(stateJSON data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let statuses = root["status"] as? [String: Any] else { return }
        func int(_ key: Int) -> Int? { (statuses[String(key)] as? NSNumber)?.intValue }

        status.connection = .connected
        status.lastError = nil
        status.isRecording = int(StatusID.encoding) == 1
        status.recordingSeconds = status.isRecording ? int(StatusID.videoProgressSeconds) : nil
        status.batteryPercent = int(StatusID.internalBatteryPercent)
        if let kb = int(StatusID.remainingSpaceKB) { status.storageFreeBytes = Int64(kb) * 1024 }
        if let seconds = int(StatusID.remainingVideoSeconds) { status.storageRemainingMinutes = seconds / 60 }
        publish()
    }

    private func markTransientError(_ error: Error) {
        status.lastError = error.localizedDescription
        publish()
    }

    private func publish() { statusChannel.send(status) }
}
