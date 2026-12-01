import Foundation
import UIKit

/// Cámara simulada para probar la UI sin hardware (también en el simulador).
@MainActor
final class MockCameraDriver: CameraDriver {
    let id = UUID()
    let displayName: String
    let brand: CameraBrand
    let capabilities = CameraCapabilities.all

    var statusUpdates: AsyncStream<CameraStatus> { statusChannel.stream }
    var previewUpdates: AsyncStream<CGImage> { previewChannel.stream }

    private let statusChannel = EventChannel<CameraStatus>()
    private let previewChannel = EventChannel<CGImage>()
    private var status = CameraStatus()
    private var recordingStartedAt: Date?
    private var ticker: Task<Void, Never>?
    private let tint: UIColor

    init(name: String, brand: CameraBrand = .mock, tint: UIColor = .systemIndigo) {
        self.displayName = name
        self.brand = brand
        self.tint = tint
    }

    func connect() async throws {
        status.connection = .connecting
        statusChannel.send(status)
        try await Task.sleep(for: .milliseconds(400))
        status = CameraStatus(connection: .connected, isRecording: false,
                              batteryPercent: Int.random(in: 55...100),
                              storageFreeBytes: Int64.random(in: 20...120) * 1_000_000_000,
                              storageRemainingMinutes: Int.random(in: 40...240),
                              iso: 800, whiteBalanceKelvin: 5600)
        statusChannel.send(status)
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.tick()
            }
        }
    }

    func disconnect() async {
        ticker?.cancel()
        ticker = nil
        status.connection = .disconnected
        statusChannel.send(status)
    }

    func startRecording() async throws {
        guard status.connection == .connected else { throw CameraDriverError.notConnected }
        try await Task.sleep(for: .milliseconds(Int.random(in: 50...250))) // latencia simulada
        status.isRecording = true
        recordingStartedAt = Date()
        status.recordingSeconds = 0
        statusChannel.send(status)
    }

    func stopRecording() async throws {
        guard status.connection == .connected else { throw CameraDriverError.notConnected }
        try await Task.sleep(for: .milliseconds(Int.random(in: 50...250)))
        status.isRecording = false
        recordingStartedAt = nil
        status.recordingSeconds = nil
        statusChannel.send(status)
    }

    func apply(_ setting: CameraSetting) async throws {
        switch setting {
        case .iso(let value): status.iso = value
        case .whiteBalance(let kelvin): status.whiteBalanceKelvin = kelvin
        }
        statusChannel.send(status)
    }

    // MARK: - Simulación

    private func tick() {
        if let start = recordingStartedAt {
            status.recordingSeconds = Int(Date().timeIntervalSince(start))
            if Int.random(in: 0..<20) == 0, let b = status.batteryPercent { status.batteryPercent = max(0, b - 1) }
        }
        statusChannel.send(status)
        if let image = renderFrame() { previewChannel.send(image) }
    }

    private func renderFrame() -> CGImage? {
        let size = CGSize(width: 480, height: 270)
        let renderer = UIGraphicsImageRenderer(size: size)
        let label = "\(displayName)  \(Date().formatted(date: .omitted, time: .standard))"
        let isRecording = status.isRecording
        let color = tint
        let image = renderer.image { ctx in
            color.withAlphaComponent(0.85).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            // Barras de "luces de discoteca" para que se note el movimiento.
            let phase = CGFloat(Int(Date().timeIntervalSince1970 * 2) % 8)
            for i in 0..<8 {
                let alpha: CGFloat = (CGFloat(i) == phase) ? 0.6 : 0.12
                UIColor.white.withAlphaComponent(alpha).setFill()
                ctx.fill(CGRect(x: CGFloat(i) * 60, y: 0, width: 30, height: size.height))
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .bold),
                .foregroundColor: isRecording ? UIColor.systemRed : UIColor.white
            ]
            (label as NSString).draw(at: CGPoint(x: 16, y: size.height - 40), withAttributes: attrs)
        }
        return image.cgImage
    }
}
