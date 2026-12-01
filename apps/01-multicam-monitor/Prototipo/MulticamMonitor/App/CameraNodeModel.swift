import Foundation
import AVFoundation
import MultipeerConnectivity
import Observation
import UIKit

/// Modelo del modo "cámara": une CameraNodeController (captura) con PeerSession (red).
@Observable
final class CameraNodeModel {
    let controller = CameraNodeController()
    var captureState = NodeCaptureState()
    var monitors: [String] = []
    var permissionDenied = false

    @ObservationIgnored private var peerSession: PeerSession?
    @ObservationIgnored private var statusLoop: Task<Void, Never>?

    @MainActor
    func start() async {
        guard peerSession == nil else { return }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            permissionDenied = true
            return
        }
        UIDevice.current.isBatteryMonitoringEnabled = true

        let session = PeerSession(role: .camera, displayName: UIDevice.current.name)
        session.handler = self
        controller.setPreviewHandler { [weak session] jpeg in
            session?.sendFrameToAll(jpeg)
        }
        session.start()
        peerSession = session
        controller.start()

        statusLoop = Task { [weak self] in
            while !Task.isCancelled {
                self?.publishStatus()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @MainActor
    func stop() {
        statusLoop?.cancel()
        statusLoop = nil
        controller.setPreviewHandler(nil)
        controller.stop()
        peerSession?.stop()
        peerSession = nil
        monitors = []
    }

    /// Botón REC local (el operador también puede grabar desde el propio iPhone).
    @MainActor
    func toggleLocalRecording() {
        let command: PeerCommand = captureState.isRecording ? .stopRecording : .startRecording
        controller.perform(command) { [weak self] in
            Task { @MainActor in self?.publishStatus() }
        }
    }

    @MainActor
    func publishStatus() {
        let snapshot = controller.snapshot()
        captureState = snapshot

        var status = CameraStatus()
        status.connection = .connected
        status.isRecording = snapshot.isRecording
        status.recordingSeconds = snapshot.recordingSeconds
        status.iso = snapshot.iso
        status.whiteBalanceKelvin = snapshot.whiteBalanceKelvin
        status.lastError = snapshot.lastError
        let level = UIDevice.current.batteryLevel
        status.batteryPercent = level >= 0 ? Int((level * 100).rounded()) : nil
        status.storageFreeBytes = Self.freeDiskBytes()
        try? peerSession?.sendToAll(.status(status))
    }

    private static func freeDiskBytes() -> Int64? {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

extension CameraNodeModel: PeerSessionHandler {
    @MainActor
    func peerSession(_ session: PeerSession, peer: MCPeerID, didChange state: MCSessionState) {
        monitors = session.connectedPeers.map(\.displayName)
        if state == .connected { publishStatus() }
    }

    @MainActor
    func peerSession(_ session: PeerSession, peer: MCPeerID, didReceive message: PeerMessage) {
        guard case .command(let command) = message else { return }
        controller.perform(command) { [weak self] in
            Task { @MainActor in self?.publishStatus() }
        }
    }
}
