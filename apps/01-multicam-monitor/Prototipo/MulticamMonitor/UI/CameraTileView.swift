import SwiftUI

/// Tile de una cámara: preview 16:9 + cabecera (nombre, marca, REC) + pie (batería, soporte, ISO, WB).
@MainActor
struct CameraTileView: View {
    let tile: CameraTile

    private var status: CameraStatus { tile.status }

    var body: some View {
        Color.black
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let preview = tile.preview {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: tile.driver.brand.symbolName)
                            .font(.largeTitle)
                        Text(placeholderText)
                            .font(.caption)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary)
                    .padding()
                }
            }
            .clipped()
            .overlay(alignment: .top) { header }
            .overlay(alignment: .bottom) { footer }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(status.isRecording ? Color.red : Color.gray.opacity(0.4),
                            lineWidth: status.isRecording ? 4 : 1)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityHint("Toca para grabar o parar esta cámara")
    }

    private var placeholderText: String {
        switch status.connection {
        case .connected: return tile.driver.capabilities.liveView ? "Esperando vídeo…" : "Sin live view (solo control)"
        case .connecting: return "Conectando…"
        case .disconnected: return "Desconectada"
        case .failed: return status.lastError ?? "Error"
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(connectionColor)
                .frame(width: 8, height: 8)
            Text(tile.driver.displayName)
                .font(.subheadline.bold())
                .lineLimit(1)
            Text(tile.driver.brand.displayName)
                .font(.caption2.bold())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.15), in: Capsule())
            Spacer()
            if status.isRecording {
                HStack(spacing: 4) {
                    Circle().fill(.red).frame(width: 10, height: 10)
                    Text("REC " + Self.timecode(status.recordingSeconds))
                        .font(.caption.monospacedDigit().bold())
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.6), in: Capsule())
            }
        }
        .padding(8)
        .background(LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error = status.lastError, status.connection != .failed {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .lineLimit(1)
            }
            HStack(spacing: 12) {
                metric(symbol: batterySymbol, text: status.batteryPercent.map { "\($0)%" })
                metric(symbol: "sdcard", text: storageText)
                metric(symbol: "camera.aperture", text: status.iso.map { "ISO \($0)" })
                metric(symbol: "thermometer.sun", text: status.whiteBalanceKelvin.map { "\($0)K" })
                Spacer(minLength: 0)
            }
        }
        .font(.caption.monospacedDigit())
        .padding(8)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
    }

    private func metric(symbol: String, text: String?) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text ?? "—")
        }
        .foregroundStyle(text == nil ? Color.secondary : Color.primary)
    }

    private var connectionColor: Color {
        switch status.connection {
        case .connected: return .green
        case .connecting: return .yellow
        case .disconnected: return .gray
        case .failed: return .red
        }
    }

    private var batterySymbol: String {
        guard let b = status.batteryPercent else { return "battery.0percent" }
        switch b {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private var storageText: String? {
        if let minutes = status.storageRemainingMinutes { return "\(minutes) min" }
        if let bytes = status.storageFreeBytes {
            return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        return nil
    }

    static func timecode(_ seconds: Int?) -> String {
        let s = max(0, seconds ?? 0)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}
