import Foundation
import MultipeerConnectivity
import ImageIO

// MARK: - Protocolo de mensajes monitor <-> iPhone cámara

enum PeerCommand: Codable, Equatable {
    case startRecording
    case stopRecording
    case setISO(Int)
    case setWhiteBalance(kelvin: Int)
    case requestStatus
}

enum PeerMessage: Codable, Equatable {
    case command(PeerCommand)
    case status(CameraStatus)
}

/// Primer byte de cada paquete: JSON de control o JPEG de preview.
private enum WireTag: UInt8 {
    case json = 0x01
    case jpeg = 0x02
}

/// Receptor de eventos (siempre en el MainActor).
@MainActor
protocol PeerSessionHandler: AnyObject {
    func peerSession(_ session: PeerSession, peer: MCPeerID, didChange state: MCSessionState)
    func peerSession(_ session: PeerSession, peer: MCPeerID, didReceive message: PeerMessage)
    func peerSession(_ session: PeerSession, peer: MCPeerID, didReceiveFrame image: CGImage)
}

extension PeerSessionHandler {
    func peerSession(_ session: PeerSession, peer: MCPeerID, didReceiveFrame image: CGImage) {}
}

// MARK: - Sesión Multipeer

/// Envoltorio de MultipeerConnectivity para los dos roles:
///  - `.camera`: anuncia el servicio y acepta al monitor.
///  - `.monitor`: busca cámaras e invita automáticamente a las que encuentra.
/// Funciona por Wi-Fi de infraestructura (router de la cabina), Wi-Fi P2P (AWDL) o Bluetooth.
/// Límite de MCSession: 8 pares en total (monitor + 7 iPhones).
/// Los callbacks de MC llegan en colas privadas: se decodifica allí y se salta al MainActor.
final class PeerSession: NSObject {
    enum Role { case camera, monitor }

    static let serviceType = "mcmon-cam" // <= 15 caracteres; debe coincidir con NSBonjourServices

    let role: Role
    let myPeerID: MCPeerID
    let session: MCSession
    weak var handler: (any PeerSessionHandler)?

    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?

    init(role: Role, displayName: String) {
        let peer = MCPeerID(displayName: String(displayName.prefix(60)))
        self.role = role
        self.myPeerID = peer
        self.session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        session.delegate = self
    }

    func start() {
        switch role {
        case .camera:
            let advertiser = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: ["kind": "iphone"],
                                                       serviceType: Self.serviceType)
            advertiser.delegate = self
            advertiser.startAdvertisingPeer()
            self.advertiser = advertiser
        case .monitor:
            let browser = MCNearbyServiceBrowser(peer: myPeerID, serviceType: Self.serviceType)
            browser.delegate = self
            browser.startBrowsingForPeers()
            self.browser = browser
        }
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        advertiser = nil
        browser = nil
        session.disconnect()
    }

    var connectedPeers: [MCPeerID] { session.connectedPeers }

    /// Control y estado: canal fiable.
    func send(_ message: PeerMessage, to peers: [MCPeerID]) throws {
        guard !peers.isEmpty else { return }
        var packet = Data([WireTag.json.rawValue])
        packet.append(try JSONEncoder().encode(message))
        try session.send(packet, toPeers: peers, with: .reliable)
    }

    func sendToAll(_ message: PeerMessage) throws {
        try send(message, to: session.connectedPeers)
    }

    /// Preview: canal no fiable (mejor perder un frame que acumular latencia). Mantener los JPEG pequeños.
    func sendFrameToAll(_ jpeg: Data) {
        let peers = session.connectedPeers
        guard !peers.isEmpty else { return }
        var packet = Data([WireTag.jpeg.rawValue])
        packet.append(jpeg)
        try? session.send(packet, toPeers: peers, with: .unreliable)
    }
}

// MARK: - MCSessionDelegate

extension PeerSession: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.handler?.peerSession(self, peer: peerID, didChange: state)
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let tag = data.first.flatMap(WireTag.init(rawValue:)) else { return }
        let payload = Data(data.dropFirst())
        switch tag {
        case .json:
            guard let message = try? JSONDecoder().decode(PeerMessage.self, from: payload) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handler?.peerSession(self, peer: peerID, didReceive: message)
            }
        case .jpeg:
            // Decodificación fuera del hilo principal.
            guard let source = CGImageSourceCreateWithData(payload as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handler?.peerSession(self, peer: peerID, didReceiveFrame: image)
            }
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String,
                 fromPeer peerID: MCPeerID) {}

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, with progress: Progress) {}

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

// MARK: - Descubrimiento

extension PeerSession: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser,
                    didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?,
                    invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // PROTOTIPO: acepta cualquier monitor. En el MVP: código de emparejamiento en `context`.
        invitationHandler(true, session)
    }
}

extension PeerSession: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID,
                 withDiscoveryInfo info: [String: String]?) {
        guard !session.connectedPeers.contains(peerID) else { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 15)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}
}
