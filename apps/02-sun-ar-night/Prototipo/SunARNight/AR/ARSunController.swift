import ARKit
import CoreImage
import SceneKit
import UIKit

/// Controla la sesión ARKit y dibuja la trayectoria del sol con SceneKit.
///
/// Sistema de coordenadas con `.gravityAndHeading` (ARKit): +Y arriba (contra la gravedad),
/// −Z = norte, +X = este, origen = posición inicial del dispositivo.
/// La trayectoria se dibuja en una "esfera celeste" de radio fijo centrada en la cámara
/// (se recentra cada frame) para que los marcadores se comporten como objetos en el infinito.
final class ARSunController: NSObject, ObservableObject, ARSCNViewDelegate {
    let sceneView = ARSCNView(frame: .zero)

    @Published private(set) var statusMessage = "Iniciando AR…"
    @Published private(set) var usesHeading = true
    /// Corrección manual de rumbo en grados (positivo = la trayectoria gira en sentido horario).
    @Published private(set) var headingOffset: Double = 0

    private let skyRoot = SCNNode()     // recentrado en la cámara cada frame
    private let pathRoot = SCNNode()    // rotado por la calibración
    private let radius: Float = 20      // metros: dentro del zFar por defecto de ARSCNView
    private let ciContext = CIContext()

    override init() {
        super.init()
        // ARSCNViewDelegate hereda ARSessionObserver: no hace falta (ni conviene) asignar session.delegate.
        sceneView.delegate = self
        sceneView.automaticallyUpdatesLighting = false
        sceneView.rendersContinuously = true
        skyRoot.addChildNode(pathRoot)
        sceneView.scene.rootNode.addChildNode(skyRoot)
    }

    // MARK: Sesión

    func start() {
        guard ARWorldTrackingConfiguration.isSupported else {
            statusMessage = "Este dispositivo no soporta ARKit world tracking"
            return
        }
        let config = ARWorldTrackingConfiguration()
        // Clave del producto: ejes alineados con la gravedad y la brújula (−Z = norte).
        config.worldAlignment = usesHeading ? .gravityAndHeading : .gravity
        // LiDAR (iPhone Pro): profundidad para atenuar con la distancia en la simulación nocturna.
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            config.frameSemantics.insert(.sceneDepth)
        }
        sceneView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func pause() {
        sceneView.session.pause()
    }

    // MARK: Dibujo

    /// Reconstruye los nodos de la trayectoria. `points` = SolarEngine.path(...).
    func update(path points: [SunPathPoint], current: SolarPosition) {
        pathRoot.childNodes.forEach { $0.removeFromParentNode() }

        // Puntos de la trayectoria (solo por encima de −3° para no ensuciar bajo el horizonte)
        for p in points where p.position.elevation > -3 {
            let color = Self.color(for: p.phase)
            let r: CGFloat = p.isHourMark ? 0.18 : 0.07
            let node = Self.sphereNode(radius: r, color: color)
            node.position = Self.vector(azimuth: p.position.azimuth, elevation: p.position.elevation, radius: radius)
            if p.isHourMark, let h = p.hour {
                let label = Self.textNode("\(h)h", color: .white)
                label.position = SCNVector3(0, 0.35, 0)
                node.addChildNode(label)
            }
            pathRoot.addChildNode(node)
        }

        // Sol actual
        let sun = Self.sphereNode(radius: 0.45, color: .systemYellow)
        sun.position = Self.vector(azimuth: current.azimuth, elevation: current.elevation, radius: radius)
        let sunLabel = Self.textNode(String(format: "Sol %.0f° / %.0f°", current.azimuth, current.elevation),
                                     color: .systemYellow)
        sunLabel.position = SCNVector3(0, 0.8, 0)
        sun.addChildNode(sunLabel)
        pathRoot.addChildNode(sun)

        // Horizonte y puntos cardinales
        for az in stride(from: 0.0, to: 360.0, by: 5.0) {
            let dot = Self.sphereNode(radius: 0.03, color: UIColor.white.withAlphaComponent(0.5))
            dot.position = Self.vector(azimuth: az, elevation: 0, radius: radius)
            pathRoot.addChildNode(dot)
        }
        for (az, name) in [(0.0, "N"), (90.0, "E"), (180.0, "S"), (270.0, "O")] {
            let label = Self.textNode(name, color: .systemRed)
            label.position = Self.vector(azimuth: az, elevation: 1.5, radius: radius)
            pathRoot.addChildNode(label)
        }
    }

    // MARK: Calibración

    /// El usuario centra el sol REAL en la retícula y pulsa: se corrige el error de la brújula.
    /// Δ = azimut de la cámara − azimut calculado del sol.
    func calibrate(toSunAzimuth sunAzimuth: Double) {
        guard let t = sceneView.session.currentFrame?.camera.transform else { return }
        let forward = -t.columns.2               // la cámara mira hacia −Z local
        let cameraAzimuth = atan2(Double(forward.x), Double(-forward.z)) * 180 / .pi
        setHeadingOffset(SolarEngine.normalize180(cameraAzimuth - sunAzimuth))
    }

    func setHeadingOffset(_ degrees: Double) {
        headingOffset = degrees
        // Rotación positiva en Y = antihoraria vista desde arriba (reduce azimut) → signo negativo.
        pathRoot.eulerAngles.y = Float(-degrees * .pi / 180)
    }

    /// Azimut/elevación hacia donde apunta el centro de la cámara (con la calibración aplicada).
    func cameraPointing() -> (azimuth: Double, elevation: Double)? {
        guard let t = sceneView.session.currentFrame?.camera.transform else { return nil }
        let f = -t.columns.2
        let az = atan2(Double(f.x), Double(-f.z)) * 180 / .pi - headingOffset
        let el = asin(Double(max(-1, min(1, f.y)))) * 180 / .pi
        return (SolarEngine.normalize360(az), el)
    }

    // MARK: Captura para la simulación nocturna

    /// Imagen de cámara limpia (sin overlays) + profundidad LiDAR en metros si existe.
    func captureFrame() -> (image: UIImage, depth: CIImage?)? {
        guard let frame = sceneView.session.currentFrame else { return nil }
        // capturedImage viene en horizontal: .right lo pone en vertical (app solo en retrato).
        let ci = CIImage(cvPixelBuffer: frame.capturedImage).oriented(.right)
        guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return nil }
        var depth: CIImage?
        if let depthMap = frame.sceneDepth?.depthMap {
            depth = CIImage(cvPixelBuffer: depthMap).oriented(.right)
        }
        return (UIImage(cgImage: cg), depth)
    }

    // MARK: ARSCNViewDelegate / SCNSceneRendererDelegate

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        // La esfera celeste sigue a la cámara (solo traslación).
        if let pov = renderer.pointOfView {
            skyRoot.simdWorldPosition = pov.simdWorldPosition
        }
    }

    // MARK: ARSessionObserver (vía ARSCNViewDelegate)

    func session(_ session: ARSession, didFailWithError error: Error) {
        // Si falla la brújula (p. ej. ARError.sensorFailed por interferencia magnética),
        // degradamos a .gravity: el usuario tendrá que calibrar con el sol.
        DispatchQueue.main.async {
            if self.usesHeading {
                self.usesHeading = false
                self.statusMessage = "Brújula no disponible: usa «Calibrar con el sol»"
                self.start()
            } else {
                self.statusMessage = "Error AR: \(error.localizedDescription)"
            }
        }
    }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        let message: String
        switch camera.trackingState {
        case .normal:
            message = usesHeading ? "AR OK · norte por brújula" : "AR OK · sin brújula (calibra)"
        case .notAvailable:
            message = "Tracking no disponible"
        case .limited(let reason):
            switch reason {
            case .initializing: message = "Inicializando…"
            case .excessiveMotion: message = "Mueve el móvil más despacio"
            case .insufficientFeatures: message = "Apunta a una zona con más detalle"
            case .relocalizing: message = "Relocalizando…"
            @unknown default: message = "Tracking limitado"
            }
        }
        DispatchQueue.main.async { self.statusMessage = message }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        DispatchQueue.main.async { self.statusMessage = "Sesión AR interrumpida" }
    }

    // MARK: Helpers geométricos

    /// Azimut (desde el norte, horario) + elevación → vector en el mundo ARKit (−Z norte, +X este).
    static func vector(azimuth: Double, elevation: Double, radius: Float) -> SCNVector3 {
        let a = azimuth * .pi / 180, e = elevation * .pi / 180
        return SCNVector3(Float(cos(e) * sin(a)) * radius,
                          Float(sin(e)) * radius,
                          Float(-cos(e) * cos(a)) * radius)
    }

    static func color(for phase: LightPhase) -> UIColor {
        switch phase {
        case .day: return .white
        case .goldenHour: return .systemOrange
        case .blueHour: return .systemBlue
        case .nauticalTwilight, .astronomicalTwilight, .night: return .systemIndigo
        }
    }

    static func sphereNode(radius: CGFloat, color: UIColor) -> SCNNode {
        let sphere = SCNSphere(radius: radius)
        sphere.segmentCount = 12
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = .constant
        sphere.firstMaterial = material
        return SCNNode(geometry: sphere)
    }

    static func textNode(_ string: String, color: UIColor) -> SCNNode {
        let text = SCNText(string: string, extrusionDepth: 0)
        text.font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        text.flatness = 0.3
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = .constant
        text.firstMaterial = material
        let node = SCNNode(geometry: text)
        let (minB, maxB) = node.boundingBox
        node.pivot = SCNMatrix4MakeTranslation((minB.x + maxB.x) / 2, minB.y, 0)
        node.scale = SCNVector3(0.05, 0.05, 0.05)
        node.constraints = [SCNBillboardConstraint()]
        return node
    }
}
