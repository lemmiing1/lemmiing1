import Foundation

// Modelos Codable de Resources/database.json (cámaras, modos de grabación y objetivos).

struct Resolution: Codable, Hashable {
    var width: Int
    var height: Int
}

struct RecordingMode: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var widthMM: Double
    var heightMM: Double
    var resolution: Resolution
    var verified: Bool
    var scaled: Bool?
    var note: String?
}

struct CameraBody: Codable, Hashable, Identifiable {
    var id: String
    var brand: String
    var model: String
    var category: String
    var mount: String?
    var sensorWidthMM: Double
    var sensorHeightMM: Double
    var verified: Bool
    var source: String?
    var modes: [RecordingMode]

    var displayName: String { "\(brand) \(model)" }
}

struct FocalRange: Codable, Hashable {
    var min: Double
    var max: Double
}

struct LensSet: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case prime, zoom }

    var id: String
    var brand: String
    var name: String
    var kind: Kind
    var coverage: String
    var imageCircleMM: Double
    var squeeze: Double
    var focalLengths: [Double]?
    var focalRange: FocalRange?
    var verified: Bool
    var note: String?
    var source: String?

    var displayName: String {
        squeeze > 1 ? "\(brand) \(name) (\(String(format: "%g", squeeze))x)" : "\(brand) \(name)"
    }

    /// Focales que ofrece el picker: las del set o pasos razonables dentro del zoom.
    var selectableFocals: [Double] {
        if let focalLengths { return focalLengths }
        guard let r = focalRange else { return [] }
        let candidates: [Double] = [8, 10, 12, 14, 16, 18, 21, 24, 28, 32, 35, 40, 50, 60, 70, 85, 100, 135, 150, 180, 200, 250, 290, 300, 400, 500, 600, 800]
        var list = candidates.filter { $0 >= r.min && $0 <= r.max }
        if list.first != r.min { list.insert(r.min, at: 0) }
        if list.last != r.max { list.append(r.max) }
        return list
    }
}

struct CameraDatabase: Codable {
    var schemaVersion: Int
    var cameras: [CameraBody]
    var lenses: [LensSet]

    enum LoadError: Error { case missingResource }

    static func load(from bundle: Bundle = .main) throws -> CameraDatabase {
        guard let url = bundle.url(forResource: "database", withExtension: "json") else {
            throw LoadError.missingResource
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(CameraDatabase.self, from: data)
    }

    func camera(id: String) -> CameraBody? { cameras.first { $0.id == id } }
    func lens(id: String) -> LensSet? { lenses.first { $0.id == id } }
}
