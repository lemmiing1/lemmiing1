import Foundation
import CoreGraphics

/// STUB documentado para Sony (A1, FX3, FX30, FX6, FX5...).
///
/// Camino previsto (ver INFORME.md §1 y §4):
///  - Sony "Camera Remote Command": extensión propietaria de PTP (ISO 15740), gratuita, permite vender apps
///    y no depende del SO -> se puede implementar en Swift puro sobre Network.framework.
///    El "Camera Remote SDK" (C++) NO sirve en iOS: solo Windows/macOS/Linux.
///  - Transporte: PTP/IP (TCP, puerto estándar 15740): canal de comandos + canal de eventos.
///    Secuencia: Init Command Request -> Init Event Request -> OpenSession -> conexión SDIO de Sony
///    -> lectura de propiedades (ISO, WB, batería, soporte, estado REC) -> comandos (REC, ISO, WB).
///  - Live view: objeto JPEG que se pide en bucle (GetObject sobre un handle especial de live view).
///  - La cámara debe estar en modo estación (STA) unida al router de la cabina y con
///    "Control remoto por PC/Wi-Fi" activado; con "Access Authentication" activado hace falta
///    implementar el handshake de autenticación (pendiente de confirmar en la doc de Sony).
///  - Opcodes/propiedades concretos: SOLO de la documentación oficial (requiere registro y aceptar licencia).
///
/// Mientras tanto, este driver solo informa de que no está implementado.
@MainActor
final class SonyDriver: CameraDriver {
    let id = UUID()
    let displayName: String
    let brand: CameraBrand = .sony
    let capabilities = CameraCapabilities.all // objetivo del MVP
    let host: String

    var statusUpdates: AsyncStream<CameraStatus> { statusChannel.stream }
    var previewUpdates: AsyncStream<CGImage> { previewChannel.stream }

    private let statusChannel = EventChannel<CameraStatus>()
    private let previewChannel = EventChannel<CGImage>()

    init(name: String, host: String) {
        self.displayName = name
        self.host = host
    }

    func connect() async throws {
        let error = CameraDriverError.notImplemented("Sony PTP/IP (Camera Remote Command)")
        statusChannel.send(CameraStatus(connection: .failed, lastError: error.localizedDescription))
        throw error
    }

    func disconnect() async {}
    func startRecording() async throws { throw CameraDriverError.notConnected }
    func stopRecording() async throws { throw CameraDriverError.notConnected }
    func apply(_ setting: CameraSetting) async throws { throw CameraDriverError.notConnected }
}

/// STUB para DJI Osmo. No hay SDK móvil público para Osmo Action / Pocket / 360.
/// DJI publica un demo (ESP32) del protocolo "R SDK" por BLE para Osmo Action 4/5 Pro/6 y Osmo 360
/// (REC, modos, GPS). Si su licencia lo permite, se portaría a CoreBluetooth en una fase 2.
/// Live view: solo vía app DJI Mimo / livestream RTMP; no hay acceso a preview de terceros.
@MainActor
final class DJIDriver: CameraDriver {
    let id = UUID()
    let displayName: String
    let brand: CameraBrand = .dji
    let capabilities = CameraCapabilities(record: true) // objetivo de fase 2

    var statusUpdates: AsyncStream<CameraStatus> { statusChannel.stream }
    var previewUpdates: AsyncStream<CGImage> { previewChannel.stream }

    private let statusChannel = EventChannel<CameraStatus>()
    private let previewChannel = EventChannel<CGImage>()

    init(name: String) { self.displayName = name }

    func connect() async throws {
        let error = CameraDriverError.notImplemented("DJI Osmo (protocolo BLE R SDK)")
        statusChannel.send(CameraStatus(connection: .failed, lastError: error.localizedDescription))
        throw error
    }

    func disconnect() async {}
    func startRecording() async throws { throw CameraDriverError.notConnected }
    func stopRecording() async throws { throw CameraDriverError.notConnected }
    func apply(_ setting: CameraSetting) async throws { throw CameraDriverError.notConnected }
}
