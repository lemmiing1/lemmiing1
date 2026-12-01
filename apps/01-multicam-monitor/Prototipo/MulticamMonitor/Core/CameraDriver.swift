import Foundation
import CoreGraphics

// MARK: - Modelo común a todas las marcas

enum CameraBrand: String, Codable, CaseIterable {
    case sony, gopro, dji, iphone, mock

    var displayName: String {
        switch self {
        case .sony: return "Sony"
        case .gopro: return "GoPro"
        case .dji: return "DJI"
        case .iphone: return "iPhone"
        case .mock: return "Demo"
        }
    }

    var symbolName: String {
        switch self {
        case .sony: return "video"
        case .gopro: return "camera.aperture"
        case .dji: return "camera.on.rectangle"
        case .iphone: return "iphone"
        case .mock: return "sparkles.tv"
        }
    }
}

enum ConnectionState: String, Codable {
    case disconnected, connecting, connected, failed
}

/// Estado normalizado que pinta cada tile. Los campos opcionales son "desconocido".
struct CameraStatus: Codable, Equatable {
    var connection: ConnectionState = .disconnected
    var isRecording: Bool = false
    var recordingSeconds: Int?
    var batteryPercent: Int?
    var storageFreeBytes: Int64?
    var storageRemainingMinutes: Int?
    var iso: Int?
    var whiteBalanceKelvin: Int?
    var lastError: String?
}

/// Qué sabe hacer cada driver (la UI oculta lo que no esté soportado).
struct CameraCapabilities: Equatable {
    var record = false
    var liveView = false
    var iso = false
    var whiteBalance = false
    var battery = false
    var storage = false

    static let all = CameraCapabilities(record: true, liveView: true, iso: true,
                                        whiteBalance: true, battery: true, storage: true)
}

enum CameraSetting: Equatable {
    case iso(Int)
    case whiteBalance(kelvin: Int)
}

enum CameraDriverError: LocalizedError {
    case notImplemented(String)
    case notConnected
    case invalidAddress
    case http(statusCode: Int)
    case bluetooth(String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .notImplemented(let what): return "No implementado: \(what)"
        case .notConnected: return "Cámara no conectada"
        case .invalidAddress: return "Dirección no válida"
        case .http(let code): return "Error HTTP \(code)"
        case .bluetooth(let msg): return "Bluetooth: \(msg)"
        case .unsupported(let what): return "No soportado: \(what)"
        }
    }
}

// MARK: - Protocolo común

/// Contrato que implementa cada marca. Todo el estado del driver vive en el MainActor;
/// el trabajo de red se hace con async/await (URLSession, actores o callbacks de frameworks).
@MainActor
protocol CameraDriver: AnyObject {
    var id: UUID { get }
    var displayName: String { get }
    var brand: CameraBrand { get }
    var capabilities: CameraCapabilities { get }

    /// Flujo de estados (un único consumidor: AppModel).
    var statusUpdates: AsyncStream<CameraStatus> { get }
    /// Flujo de fotogramas de preview ya decodificados (vacío si no hay live view).
    var previewUpdates: AsyncStream<CGImage> { get }

    func connect() async throws
    func disconnect() async
    func startRecording() async throws
    func stopRecording() async throws
    func apply(_ setting: CameraSetting) async throws
}

// MARK: - Utilidad: canal AsyncStream con su continuación

struct EventChannel<Element> {
    let stream: AsyncStream<Element>
    let continuation: AsyncStream<Element>.Continuation

    init(bufferingNewest count: Int = 1) {
        let pair = AsyncStream.makeStream(of: Element.self, bufferingPolicy: .bufferingNewest(count))
        stream = pair.stream
        continuation = pair.continuation
    }

    func send(_ value: Element) { continuation.yield(value) }
    func finish() { continuation.finish() }
}
