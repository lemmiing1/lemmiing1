import XCTest
@testable import DirectorViewfinder

final class StoreAndDatabaseTests: XCTestCase {

    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testDatabaseLoadsAndIsCoherent() throws {
        let db = try CameraDatabase.load()
        XCTAssertGreaterThanOrEqual(db.cameras.filter { $0.category != "generic" }.count, 25)
        XCTAssertGreaterThanOrEqual(db.lenses.count, 15)
        for cam in db.cameras where cam.category != "generic" {
            for mode in cam.modes {
                XCTAssertLessThanOrEqual(mode.widthMM, cam.sensorWidthMM + 0.5, "\(cam.id)/\(mode.id)")
                XCTAssertLessThanOrEqual(mode.heightMM, cam.sensorHeightMM + 0.5, "\(cam.id)/\(mode.id)")
            }
        }
        XCTAssertFalse(db.lenses.contains { $0.selectableFocals.isEmpty })
    }

    private func sampleShot() -> Shot {
        Shot(id: UUID(), createdAt: Date(), project: "Test", scene: "12", shotLabel: "3A", take: "1",
             notes: "nota, con \"comillas\"", cameraID: "arri-alexa-35", cameraName: "ARRI ALEXA 35",
             modeName: "4.6K 3:2 Open Gate", sensorWidthMM: 27.99, sensorHeightMM: 19.22, lensName: "ZEISS CP.3",
             focalLengthMM: 35, squeeze: 1, deliveryAspectName: "2.39:1 Scope", deliveryAspect: 2.39,
             horizontalFOV: 43.6, verticalFOV: 30.6, equivalentFocalFF: 45, phoneZoomFactor: 2.1, outOfRange: false,
             latitude: 40.4168, longitude: -3.7038, altitude: 650, horizontalAccuracy: 10,
             originalFile: ShotFiles.original, framedFile: nil, deviceModel: "iPhone", appVersion: "0.1")
    }

    @MainActor
    func testSaveIsPersistedBeforeReturnAndSurvivesReload() async throws {
        let store = ShotStore(rootURL: tempRoot)
        let shot = try await store.saveCaptured(originalData: Data([0xFF, 0xD8, 0xFF, 0xD9]), shot: sampleShot())
        // Al volver de saveCaptured, original y metadatos ya están en disco.
        let dir = store.directory(for: shot)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(ShotFiles.original).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(ShotFiles.metadata).path))

        let reopened = ShotStore(rootURL: tempRoot)   // simula relanzar la app
        XCTAssertEqual(reopened.shots.map(\.id), [shot.id])
        XCTAssertEqual(reopened.shots.first?.scene, "12")
    }

    @MainActor
    func testOrphanImageIsRecovered() throws {
        let id = UUID()
        let dir = tempRoot.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data([0xFF, 0xD8]).write(to: dir.appendingPathComponent(ShotFiles.original))
        let store = ShotStore(rootURL: tempRoot)
        XCTAssertEqual(store.shots.count, 1)
        XCTAssertEqual(store.shots.first?.id, id)
        XCTAssertEqual(store.shots.first?.recovered, true)
    }

    func testCSVEscaping() {
        let csv = Exporter.csv(for: [sampleShot()])
        let lines = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], Exporter.csvHeader.joined(separator: ","))
        XCTAssertTrue(lines[1].contains("\"nota, con \"\"comillas\"\"\""))
        XCTAssertTrue(lines[1].contains("40.416800"))
    }
}
