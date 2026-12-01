import Foundation

/// Nombres de fichero fuera del MainActor para usarlos desde Task.detached.
enum ShotFiles {
    static let original = "original.jpg"
    static let framed = "framed.jpg"
    static let metadata = "shot.json"
}

/// Persistencia robusta de planos: un directorio por plano con ficheros escritos
/// de forma ATÓMICA (fichero temporal + rename, `Data.WritingOptions.atomic`).
///
/// Orden de escritura (diseñado contra el fallo típico de "fotos perdidas"):
///  1. original.jpg   -> los bytes tal cual salen de AVCapturePhotoOutput, sin procesar.
///  2. shot.json      -> metadatos completos. A partir de aquí la UI confirma "Guardado".
///  3. framed.jpg     -> recorte al encuadre simulado (derivado, se puede regenerar).
///  4. shot.json      -> se reescribe con framedFile.
/// Si la app muere entre 1 y 2, al arrancar se recupera la carpeta huérfana.
/// Nunca se borra nada automáticamente.
@MainActor
final class ShotStore: ObservableObject {
    @Published private(set) var shots: [Shot] = []
    @Published private(set) var lastError: String?

    let rootURL: URL

    /// Por defecto: Application Support/Shots (incluido en la copia de iCloud/Finder,
    /// no visible en Archivos y no purgable por el sistema, a diferencia de Caches/tmp).
    init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true))
                ?? FileManager.default.temporaryDirectory
            self.rootURL = base.appendingPathComponent("Shots", isDirectory: true)
        }
        do {
            try FileManager.default.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
        } catch {
            lastError = "No se pudo crear la carpeta de planos: \(error.localizedDescription)"
        }
        reload()
    }

    // MARK: - Lectura

    func reload() {
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        var loaded: [Shot] = []
        let decoder = Self.makeDecoder()
        for dir in dirs where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let meta = dir.appendingPathComponent(ShotFiles.metadata)
            if let data = try? Data(contentsOf: meta), let shot = try? decoder.decode(Shot.self, from: data) {
                loaded.append(shot)
            } else if fm.fileExists(atPath: dir.appendingPathComponent(ShotFiles.original).path),
                      let recovered = recoverOrphan(at: dir) {
                loaded.append(recovered)
            }
        }
        shots = loaded.sorted { $0.createdAt < $1.createdAt }
    }

    /// Reconstruye metadatos mínimos para una imagen sin shot.json (cierre inesperado).
    private func recoverOrphan(at dir: URL) -> Shot? {
        guard let id = UUID(uuidString: dir.lastPathComponent) else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(ShotFiles.original).path)
        let date = (attrs?[.creationDate] as? Date) ?? Date()
        let shot = Shot(id: id, createdAt: date, project: "", scene: "?", shotLabel: "?", take: "?",
                        notes: "Recuperado tras cierre inesperado", cameraID: "", cameraName: "?", modeName: "?",
                        sensorWidthMM: 0, sensorHeightMM: 0, lensName: "?", focalLengthMM: 0, squeeze: 1,
                        deliveryAspectName: "?", deliveryAspect: nil, horizontalFOV: 0, verticalFOV: 0,
                        equivalentFocalFF: 0, phoneZoomFactor: 1, outOfRange: false, latitude: nil, longitude: nil,
                        altitude: nil, horizontalAccuracy: nil, originalFile: ShotFiles.original, framedFile: nil,
                        deviceModel: "", appVersion: "", recovered: true)
        try? Self.writeMetadata(shot, in: dir)
        return shot
    }

    func directory(for shot: Shot) -> URL {
        rootURL.appendingPathComponent(shot.id.uuidString, isDirectory: true)
    }

    /// Imagen preferida para mostrar/exportar: la encuadrada si existe, si no la original.
    func displayImageURL(for shot: Shot) -> URL {
        let dir = directory(for: shot)
        if let framed = shot.framedFile, FileManager.default.fileExists(atPath: dir.appendingPathComponent(framed).path) {
            return dir.appendingPathComponent(framed)
        }
        return dir.appendingPathComponent(shot.originalFile)
    }

    // MARK: - Escritura

    /// Guarda original + metadatos. Devuelve cuando ambos están en disco (fase 1 y 2).
    /// La UI SOLO debe confirmar la captura tras el retorno sin error.
    func saveCaptured(originalData: Data, shot: Shot) async throws -> Shot {
        let dir = directory(for: shot)
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try originalData.write(to: dir.appendingPathComponent(ShotFiles.original),
                                   options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try ShotStore.writeMetadata(shot, in: dir)
        }.value
        shots.append(shot)
        return shot
    }

    /// Fase 3-4: añade la imagen encuadrada (derivada). Un fallo aquí no pierde el plano.
    func attachFramedImage(_ jpeg: Data, to shot: Shot) async {
        let dir = directory(for: shot)
        var updated = shot
        updated.framedFile = ShotFiles.framed
        let snapshot = updated
        do {
            try await Task.detached(priority: .utility) {
                try jpeg.write(to: dir.appendingPathComponent(ShotFiles.framed),
                               options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                try ShotStore.writeMetadata(snapshot, in: dir)
            }.value
            replace(updated)
        } catch {
            lastError = "La imagen encuadrada no se pudo guardar (el original está a salvo): \(error.localizedDescription)"
        }
    }

    func update(_ shot: Shot) {
        do {
            try Self.writeMetadata(shot, in: directory(for: shot))
            replace(shot)
        } catch {
            lastError = "No se pudo actualizar el plano: \(error.localizedDescription)"
        }
    }

    /// Borrado explícito del usuario: se mueve a una papelera interna en vez de borrar.
    func moveToTrash(_ shot: Shot) {
        let trash = rootURL.deletingLastPathComponent().appendingPathComponent("ShotsTrash", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: directory(for: shot),
                                             to: trash.appendingPathComponent(shot.id.uuidString, isDirectory: true))
            shots.removeAll { $0.id == shot.id }
        } catch {
            lastError = "No se pudo borrar: \(error.localizedDescription)"
        }
    }

    private func replace(_ shot: Shot) {
        if let i = shots.firstIndex(where: { $0.id == shot.id }) { shots[i] = shot }
    }

    // MARK: - Helpers (nonisolated: se usan desde Task.detached)

    nonisolated static func writeMetadata(_ shot: Shot, in dir: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(shot)
        try data.write(to: dir.appendingPathComponent(ShotFiles.metadata),
                       options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    nonisolated static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
