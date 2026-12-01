import Foundation
import CoreGraphics
import MultipeerConnectivity

/// Lado MONITOR de un iPhone que funciona como cámara (ver CameraNodeController).
/// Los comandos viajan por MultipeerConnectivity; el estado y los JPEG de preview vuelven por la misma sesión.
@MainActor
final class RemoteiPhoneDriver: CameraDriver {
    let id = UUID()
    let displayName: String
    let brand: CameraBrand = .iphone
    let capabilities = CameraCapabilities.all
    let peerID: MCPeerID

    var statusUpdates: AsyncStream<CameraStatus> { statusChannel.stream }
    var previewUpdates: AsyncStream<CGImage> { previewChannel.stream }

    private weak var peerSession: PeerSession?
    private let statusChannel = EventChannel<CameraStatus>()
    private let previewChannel = EventChannel<CGImage>(bufferingNewest: 1)
    private var status = CameraStatus(connection: .connected)

    init(peerID: MCPeerID, peerSession: PeerSession) {
        self.peerID = peerID
        self.peerSession = peerSession
        self.displayName = peerID.displayName
    }

    func connect() async throws {
        // La conexión la gestiona Multipeer; pedimos estado inicial.
        try send(.requestStatus)
    }

    func disconnect() async {
        setConnected(false)
    }

    func startRecording() async throws { try send(.startRecording) }
    func stopRecording() async throws { try send(.stopRecording) }

    func apply(_ setting: CameraSetting) async throws {
        switch setting {
        case .iso(let value): try send(.setISO(value))
        case .whiteBalance(let kelvin): try send(.setWhiteBalance(kelvin: kelvin))
        }
    }

    // MARK: - Entradas desde PeerSession (MainActor)

    func handle(status newStatus: CameraStatus) {
        status = newStatus
        status.connection = .connected
        statusChannel.send(status)
    }

    func handle(frame: CGImage) {
        previewChannel.send(frame)
    }

    func setConnected(_ connected: Bool) {
        status.connection = connected ? .connected : .disconnected
        statusChannel.send(status)
    }

    private func send(_ command: PeerCommand) throws {
        guard let peerSession, status.connection == .connected else { throw CameraDriverError.notConnected }
        try peerSession.send(.command(command), to: [peerID])
    }
}
