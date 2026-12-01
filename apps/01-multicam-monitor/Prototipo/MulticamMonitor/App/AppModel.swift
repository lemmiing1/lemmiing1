import Foundation
import CoreGraphics
import MultipeerConnectivity
import Observation
import UIKit

/// Un tile de la cuadrícula: driver + último estado + último frame.
@Observable
final class CameraTile: Identifiable {
    let id: UUID
    let driver: any CameraDriver
    var status = CameraStatus()
    var preview: CGImage?
    @ObservationIgnored var tasks: [Task<Void, Never>] = []

    init(id: UUID, driver: any CameraDriver) {
        self.id = id
        self.driver = driver
    }
}

/// Modelo del modo "monitor": registro de cámaras, REC global y descubrimiento.
@Observable
final class AppModel {
    var tiles: [CameraTile] = []
    var discoveredGoPros: [DiscoveredGoPro] = []
    var lastGlobalError: String?

    @ObservationIgnored private var peerSession: PeerSession?
    @ObservationIgnored private var remoteiPhones: [MCPeerID: RemoteiPhoneDriver] = [:]
    @ObservationIgnored private var goProBLE: GoProBLEController?

    var recordingCount: Int { tiles.filter { $0.status.isRecording }.count }
    var connectedCount: Int { tiles.filter { $0.status.connection == .connected }.count }

    // MARK: - Arranque

    /// Empieza a buscar iPhones en modo cámara (Multipeer).
    @MainActor
    func startMonitorServices() {
        guard peerSession == nil else { return }
        let session = PeerSession(role: .monitor, displayName: "Monitor-\(UIDevice.current.name)")
        session.handler = self
        session.start()
        peerSession = session
    }

    @MainActor
    func stopMonitorServices() {
        peerSession?.stop()
        peerSession = nil
    }

    /// Crea el gestor BLE bajo demanda (así el permiso de Bluetooth solo se pide al usarlo).
    @MainActor
    func startGoProBLEScan() {
        guard goProBLE == nil else { return }
        let controller = GoProBLEController()
        controller.onDiscoveredChange = { [weak self] list in self?.discoveredGoPros = list }
        controller.onDisconnect = { [weak self] id in self?.markBLEDisconnected(id) }
        goProBLE = controller
    }

    // MARK: - Alta / baja de cámaras

    @MainActor
    func addMockCameras() {
        let colors: [UIColor] = [.systemIndigo, .systemTeal, .systemPink, .systemOrange]
        let names = ["Sony FX3 (demo)", "GoPro cabina (demo)", "Osmo Pocket (demo)", "iPhone pista (demo)"]
        let brands: [CameraBrand] = [.sony, .gopro, .dji, .iphone]
        for i in names.indices {
            add(MockCameraDriver(name: names[i], brand: brands[i], tint: colors[i]))
        }
    }

    @MainActor
    func addGoProHTTP(name: String, host: String, useCOHN: Bool, username: String, password: String) {
        let scheme = useCOHN ? "https" : "http"
        guard let url = URL(string: "\(scheme)://\(host)") else {
            lastGlobalError = CameraDriverError.invalidAddress.localizedDescription
            return
        }
        let client = GoProHTTPClient(baseURL: url,
                                     username: useCOHN ? username : nil,
                                     password: useCOHN ? password : nil)
        add(GoProDriver(name: name, transport: .http(client)))
    }

    @MainActor
    func addGoProBLE(_ gopro: DiscoveredGoPro) {
        guard let controller = goProBLE else { return }
        add(GoProDriver(name: gopro.name, transport: .ble(peripheralID: gopro.id, controller: controller)))
    }

    @MainActor
    func addSony(name: String, host: String) {
        add(SonyDriver(name: name, host: host))
    }

    @MainActor
    func addDJI(name: String) {
        add(DJIDriver(name: name))
    }

    @MainActor
    func add(_ driver: any CameraDriver) {
        let tile = CameraTile(id: driver.id, driver: driver)
        tiles.append(tile)

        // Consumidores de los AsyncStream del driver (heredan el MainActor).
        tile.tasks.append(Task {
            for await status in driver.statusUpdates { tile.status = status }
        })
        tile.tasks.append(Task {
            for await frame in driver.previewUpdates { tile.preview = frame }
        })
        tile.tasks.append(Task {
            do {
                try await driver.connect()
            } catch {
                tile.status.connection = .failed
                tile.status.lastError = error.localizedDescription
            }
        })
    }

    @MainActor
    func remove(_ tile: CameraTile) {
        tile.tasks.forEach { $0.cancel() }
        tile.tasks.removeAll()
        tiles.removeAll { $0.id == tile.id }
        if let remote = tile.driver as? RemoteiPhoneDriver {
            remoteiPhones[remote.peerID] = nil
        }
        let driver = tile.driver
        Task { await driver.disconnect() }
    }

    // MARK: - Control

    @MainActor
    func toggleRecording(_ tile: CameraTile) async {
        do {
            if tile.status.isRecording {
                try await tile.driver.stopRecording()
            } else {
                try await tile.driver.startRecording()
            }
        } catch {
            tile.status.lastError = error.localizedDescription
        }
    }

    /// REC/STOP global: lanza los comandos en paralelo (TaskGroup) para minimizar el desfase entre cámaras.
    /// El desfase real depende de cada transporte (BLE/HTTP/Multipeer): sincronizar en post con timecode/audio.
    @MainActor
    func setRecordingAll(_ recording: Bool) async {
        let targets = tiles.filter { $0.status.connection == .connected && $0.status.isRecording != recording }
        await withTaskGroup(of: Void.self) { group in
            for tile in targets {
                let driver = tile.driver
                group.addTask { @MainActor in
                    do {
                        if recording {
                            try await driver.startRecording()
                        } else {
                            try await driver.stopRecording()
                        }
                    } catch {
                        tile.status.lastError = error.localizedDescription
                    }
                }
            }
        }
    }

    @MainActor
    func apply(_ setting: CameraSetting, to tile: CameraTile) async {
        do {
            try await tile.driver.apply(setting)
        } catch {
            tile.status.lastError = error.localizedDescription
        }
    }

    // MARK: - Privado

    @MainActor
    private func markBLEDisconnected(_ peripheralID: UUID) {
        for tile in tiles {
            if let gopro = tile.driver as? GoProDriver, gopro.blePeripheralID == peripheralID {
                gopro.markDisconnected()
            }
        }
    }
}

// MARK: - Multipeer (iPhones en modo cámara)

extension AppModel: PeerSessionHandler {
    @MainActor
    func peerSession(_ session: PeerSession, peer: MCPeerID, didChange state: MCSessionState) {
        switch state {
        case .connected:
            if let existing = remoteiPhones[peer] {
                existing.setConnected(true)
            } else {
                let driver = RemoteiPhoneDriver(peerID: peer, peerSession: session)
                remoteiPhones[peer] = driver
                add(driver)
            }
        case .notConnected:
            remoteiPhones[peer]?.setConnected(false)
        case .connecting:
            break
        @unknown default:
            break
        }
    }

    @MainActor
    func peerSession(_ session: PeerSession, peer: MCPeerID, didReceive message: PeerMessage) {
        if case .status(let status) = message {
            remoteiPhones[peer]?.handle(status: status)
        }
    }

    @MainActor
    func peerSession(_ session: PeerSession, peer: MCPeerID, didReceiveFrame image: CGImage) {
        remoteiPhones[peer]?.handle(frame: image)
    }
}
