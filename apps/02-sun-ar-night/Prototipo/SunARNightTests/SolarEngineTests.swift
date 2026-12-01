import XCTest
@testable import SunARNight

/// Valores de referencia:
///  - NREL SPA (Reda & Andreas 2003/2008, ±0.0003°) calculados con pvlib 0.16.1 `spa_python` y
///    `sun_rise_set_transit_spa` (ver tools/validate_solar.py).
///  - Meeus, Astronomical Algorithms, ej. 25.a y 28.a.
///  - Ejemplo de prueba de NREL SPA (spa_tester.c).
///  - Madrid 21-jun-2025: amanecer 06:44:47 y ocaso 21:48:33 CEST según NREL SPA (umbral −0.833°).
final class SolarEngineTests: XCTestCase {
    let madrid = (lat: 40.4168, lon: -3.7038)
    let tromso = (lat: 69.6492, lon: 18.9553)
    let madridTZ = TimeZone(identifier: "Europe/Madrid")!
    let osloTZ = TimeZone(identifier: "Europe/Oslo")!

    private func date(_ epoch: TimeInterval) -> Date { Date(timeIntervalSince1970: epoch) }

    private func assertAngle(_ a: Double, _ b: Double, accuracy: Double, _ msg: String = "",
                             file: StaticString = #filePath, line: UInt = #line) {
        let diff = abs(SolarEngine.normalize180(a - b))
        XCTAssertLessThanOrEqual(diff, accuracy, "\(msg) \(a) vs \(b)", file: file, line: line)
    }

    private func assertDate(_ d: Date?, _ epoch: TimeInterval, accuracy: TimeInterval, _ msg: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
        guard let d else { return XCTFail("\(msg): nil", file: file, line: line) }
        XCTAssertEqual(d.timeIntervalSince1970, epoch, accuracy: accuracy, msg, file: file, line: line)
    }

    // MARK: Núcleo

    func testMeeusDeclinationAndEquationOfTime() {
        // 1992-10-13 0h TD: δ aparente = −7°47′06″, E = 13m42.6s
        let (decl, eot) = SolarEngine.sunCoordinates(julianDay: 2_448_908.5)
        XCTAssertEqual(decl, -(7 + 47.0 / 60 + 6.0 / 3600), accuracy: 0.01)
        XCTAssertEqual(eot, 13 + 42.6 / 60, accuracy: 0.05)
    }

    func testNRELSPAReferenceExample() {
        // 2003-10-17 12:30:30 UTC−7, Golden (CO): cénit 50.11162°, azimut 194.34024°
        let p = SolarEngine.position(at: date(1_066_419_030), latitude: 39.742476, longitude: -105.1786)
        XCTAssertEqual(90 - p.elevation, 50.11162, accuracy: 0.02)
        assertAngle(p.azimuth, 194.34024, accuracy: 0.02)
    }

    // MARK: Posición vs NREL SPA

    func testMadridPositionsAgainstSPA() {
        let cases: [(TimeInterval, Double, Double)] = [
            (1_750_507_200, 167.0689, 72.6668), // 2025-06-21 12:00 UTC
            (1_766_307_600, 135.6096, 12.0435), // 2025-12-21 09:00 UTC
            (1_742_490_000, 256.4549, 15.6294), // 2025-03-20 17:00 UTC
        ]
        for (epoch, az, el) in cases {
            let p = SolarEngine.position(at: date(epoch), latitude: madrid.lat, longitude: madrid.lon)
            assertAngle(p.azimuth, az, accuracy: 0.05, "azimut \(epoch)")
            XCTAssertEqual(p.elevation, el, accuracy: 0.03, "elevación \(epoch)")
        }
    }

    func testSouthernHemisphereSunIsNorth() {
        // Sídney 2025-06-21 02:00 UTC (≈ mediodía local): sol al NORTE.
        let p = SolarEngine.position(at: date(1_750_471_200), latitude: -33.8688, longitude: 151.2093)
        assertAngle(p.azimuth, 359.1630, accuracy: 0.1)
        XCTAssertEqual(p.elevation, 32.7123, accuracy: 0.03)
    }

    // MARK: Eventos del día

    func testMadridSummerSolsticeEvents() {
        let d = SolarEngine.day(containing: date(1_750_507_200), latitude: madrid.lat, longitude: madrid.lon,
                                timeZone: madridTZ)
        assertDate(d.sunrise, 1_750_481_087, accuracy: 30, "amanecer (SPA 06:44:47 CEST)")
        assertDate(d.sunset, 1_750_535_313, accuracy: 30, "ocaso (SPA 21:48:33 CEST)")
        assertDate(d.solarNoon, 1_750_508_200, accuracy: 15, "mediodía solar (SPA 14:16:40 CEST)")
        XCTAssertEqual(d.noonElevation, 73.03, accuracy: 0.05)

        // Golden / blue hour (instantes verificados con SPA: elevación geométrica = umbral ±0.02°)
        assertDate(d.goldenHourEvening?.start, 1_750_532_848, accuracy: 30, "+6° tarde 21:07 CEST")
        assertDate(d.goldenHourEvening?.end, 1_750_536_518, accuracy: 30, "−4° tarde 22:08 CEST")
        assertDate(d.blueHourEvening?.end, 1_750_537_306, accuracy: 30, "−6° tarde 22:21 CEST")
        assertDate(d.goldenHourMorning?.start, 1_750_479_883, accuracy: 30, "−4° mañana")
        assertDate(d.goldenHourMorning?.end, 1_750_483_554, accuracy: 30, "+6° mañana")
        assertDate(d.blueHourMorning?.start, 1_750_479_096, accuracy: 30, "−6° mañana")
        assertDate(d.nauticalDusk, 1_750_539_843, accuracy: 30, "−12°")
        assertDate(d.astronomicalDusk, 1_750_542_825, accuracy: 30, "−18°")

        // Coherencia: los intervalos encadenan
        XCTAssertEqual(d.goldenHourEvening?.end, d.blueHourEvening?.start)
        XCTAssertEqual(d.blueHourEvening?.end, d.civilDusk)
        XCTAssertFalse(d.isPolarDay)
        XCTAssertFalse(d.isPolarNight)

        // Formato local publicado: 06:44 / 21:48
        let f = DateFormatter()
        f.timeZone = madridTZ
        f.dateFormat = "HH:mm"
        XCTAssertEqual(f.string(from: d.sunrise!), "06:44")
        XCTAssertEqual(f.string(from: d.sunset!), "21:48")
    }

    func testMadridWinterSolsticeEvents() {
        let d = SolarEngine.day(containing: date(1_766_307_600), latitude: madrid.lat, longitude: madrid.lon,
                                timeZone: madridTZ)
        assertDate(d.sunrise, 1_766_302_467, accuracy: 30, "amanecer 08:34 CET")
        assertDate(d.sunset, 1_766_335_893, accuracy: 30, "ocaso 17:51 CET")
        assertDate(d.solarNoon, 1_766_319_180, accuracy: 15, "mediodía 13:13 CET")
    }

    func testPolarDayAndNight() {
        // Tromsø: sol de medianoche en junio, noche polar en diciembre (pero con crepúsculo civil).
        let summer = SolarEngine.day(containing: date(1_750_507_200), latitude: tromso.lat, longitude: tromso.lon,
                                     timeZone: osloTZ)
        XCTAssertNil(summer.sunrise)
        XCTAssertNil(summer.sunset)
        XCTAssertTrue(summer.isPolarDay)

        let winter = SolarEngine.day(containing: date(1_766_307_600), latitude: tromso.lat, longitude: tromso.lon,
                                     timeZone: osloTZ)
        XCTAssertNil(winter.sunrise)
        XCTAssertTrue(winter.isPolarNight)
        XCTAssertNotNil(winter.civilDawn)
        XCTAssertEqual(winter.noonElevation, -2.98, accuracy: 0.05)
    }

    // MARK: Trayectoria

    func testPathSamplingAndHourMarks() {
        let path = SolarEngine.path(for: date(1_750_507_200), latitude: madrid.lat, longitude: madrid.lon,
                                    timeZone: madridTZ, stepMinutes: 10)
        XCTAssertEqual(path.count, 144)
        XCTAssertEqual(path.filter(\.isHourMark).count, 24)
        XCTAssertEqual(path.first?.hour, 0)
        let maxEl = path.map(\.position.elevation).max() ?? 0
        XCTAssertEqual(maxEl, 73.03, accuracy: 0.2) // muestreo cada 10 min
        // Por la mañana el sol está al este (az < 180), por la tarde al oeste
        let at10 = path.first { $0.hour == 10 }!
        let at18 = path.first { $0.hour == 18 }!
        XCTAssertLessThan(at10.position.azimuth, 180)
        XCTAssertGreaterThan(at18.position.azimuth, 180)
    }

    func testLightPhaseClassification() {
        XCTAssertEqual(LightPhase(geometricElevation: 10), .day)
        XCTAssertEqual(LightPhase(geometricElevation: 3), .goldenHour)
        XCTAssertEqual(LightPhase(geometricElevation: -5), .blueHour)
        XCTAssertEqual(LightPhase(geometricElevation: -10), .nauticalTwilight)
        XCTAssertEqual(LightPhase(geometricElevation: -15), .astronomicalTwilight)
        XCTAssertEqual(LightPhase(geometricElevation: -30), .night)
    }
}
