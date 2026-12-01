import Foundation

// SolarEngine: cálculo solar puro (solo Foundation), sin dependencias de UI ni de CoreLocation.
// Algoritmo: ecuaciones de la NOAA (Meeus simplificado) + refracción NOAA.
// Validado contra NREL SPA (pvlib) con tools/validate_solar.py: |Δ| < 0.02° en posición, < 0.1 min en orto/ocaso.
// Convenciones:
//   - azimuth: grados desde el NORTE VERDADERO, sentido horario (90 = este, 180 = sur).
//   - elevation: elevación APARENTE (con refracción atmosférica estándar).
//   - geometricElevation: sin refracción. Los umbrales de eventos (−0.833°, ±6°, −4°, −12°, −18°) se
//     aplican sobre la elevación geométrica, como la NOAA y la mayoría de calculadoras.

/// Posición del sol para un instante y un observador.
public struct SolarPosition: Equatable, Sendable {
    public let azimuth: Double
    public let elevation: Double
    public let geometricElevation: Double
    public let declination: Double
    /// Ecuación del tiempo en minutos.
    public let equationOfTime: Double

    public var isAboveHorizon: Bool { geometricElevation > SolarEngine.sunriseElevation }
}

/// Fase de luz según la elevación geométrica del sol (convención foto/cine habitual, configurable aparte).
public enum LightPhase: String, Sendable, CaseIterable {
    case night, astronomicalTwilight, nauticalTwilight, blueHour, goldenHour, day

    public init(geometricElevation e: Double, thresholds: SolarThresholds = .standard) {
        if e >= thresholds.goldenUpper {
            self = .day
        } else if e >= thresholds.goldenLower {
            self = .goldenHour
        } else if e >= thresholds.blueLower {
            self = .blueHour
        } else if e >= SolarEngine.nauticalElevation {
            self = .nauticalTwilight
        } else if e >= SolarEngine.astronomicalElevation {
            self = .astronomicalTwilight
        } else {
            self = .night
        }
    }
}

/// Umbrales de golden/blue hour. Por defecto: golden [−4°, +6°], blue [−6°, −4°] (convención PhotoPills;
/// otras fuentes usan golden ±6° y blue −4°…−8°, no hay definición oficial).
public struct SolarThresholds: Equatable, Sendable {
    public var goldenLower: Double
    public var goldenUpper: Double
    public var blueLower: Double

    public init(goldenLower: Double = -4, goldenUpper: Double = 6, blueLower: Double = -6) {
        self.goldenLower = goldenLower
        self.goldenUpper = goldenUpper
        self.blueLower = blueLower
    }

    public static let standard = SolarThresholds()
}

/// Un punto de la trayectoria diaria.
public struct SunPathPoint: Equatable, Sendable {
    public let date: Date
    public let position: SolarPosition
    public let phase: LightPhase
    /// true si cae en una hora en punto (hora local).
    public let isHourMark: Bool
    /// Hora local (0-23) si es marca horaria.
    public let hour: Int?
}

/// Resumen de un día solar (hora local de `timeZone`). Los opcionales son nil si el evento no ocurre
/// (sol de medianoche, noche polar, latitudes altas en verano para los crepúsculos).
public struct SolarDay: Equatable, Sendable {
    public let startOfDay: Date
    public let timeZone: TimeZone
    public let solarNoon: Date
    public let noonElevation: Double
    public let sunrise: Date?
    public let sunset: Date?
    public let civilDawn: Date?
    public let civilDusk: Date?
    public let nauticalDawn: Date?
    public let nauticalDusk: Date?
    public let astronomicalDawn: Date?
    public let astronomicalDusk: Date?
    public let goldenHourMorning: DateInterval?
    public let goldenHourEvening: DateInterval?
    public let blueHourMorning: DateInterval?
    public let blueHourEvening: DateInterval?

    /// Sol siempre por encima del horizonte (sol de medianoche).
    public let isPolarDay: Bool
    /// Sol siempre por debajo del horizonte.
    public let isPolarNight: Bool
}

public enum SolarEngine {
    public static let sunriseElevation = -0.833   // refracción 34' + semidiámetro 16'
    public static let civilElevation = -6.0
    public static let nauticalElevation = -12.0
    public static let astronomicalElevation = -18.0

    private static let d2r = Double.pi / 180
    private static let r2d = 180 / Double.pi

    // MARK: - Núcleo astronómico

    static func julianDay(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86_400.0 + 2_440_587.5
    }

    /// Declinación aparente (°) y ecuación del tiempo (min). NOAA / Meeus cap. 25 y 28.
    static func sunCoordinates(julianDay jd: Double) -> (declination: Double, equationOfTime: Double) {
        let t = (jd - 2_451_545.0) / 36_525.0
        let l0 = normalize360(280.46646 + t * (36_000.76983 + t * 0.0003032))
        let m = 357.52911 + t * (35_999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let mr = m * d2r
        let c = sin(mr) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * mr) * (0.019993 - 0.000101 * t)
            + sin(3 * mr) * 0.000289
        let trueLong = l0 + c
        let omega = (125.04 - 1_934.136 * t) * d2r
        let appLong = trueLong - 0.00569 - 0.00478 * sin(omega)
        let meanObliq = 23.0 + (26.0 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60.0) / 60.0
        let obliq = meanObliq + 0.00256 * cos(omega)
        let decl = asin(sin(obliq * d2r) * sin(appLong * d2r)) * r2d
        let y = pow(tan(obliq * d2r / 2), 2)
        let l0r = l0 * d2r
        let eot = 4 * r2d * (y * sin(2 * l0r) - 2 * e * sin(mr)
            + 4 * e * y * sin(mr) * cos(2 * l0r)
            - 0.5 * y * y * sin(4 * l0r) - 1.25 * e * e * sin(2 * mr))
        return (decl, eot)
    }

    /// Ángulo horario (°, −180…180; 0 = mediodía solar; positivo por la tarde).
    static func hourAngle(at date: Date, longitude: Double, equationOfTime: Double) -> Double {
        var secondsOfDayUTC = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400)
        if secondsOfDayUTC < 0 { secondsOfDayUTC += 86_400 }
        let trueSolarTime = secondsOfDayUTC / 60 + equationOfTime + 4 * longitude
        return normalize180(trueSolarTime / 4 - 180)
    }

    /// Corrección de refracción (°) de la NOAA a partir de la elevación geométrica.
    public static func refraction(geometricElevation e: Double) -> Double {
        if e > 85 { return 0 }
        let te = tan(e * d2r)
        let arcsec: Double
        if e > 5 {
            arcsec = 58.1 / te - 0.07 / pow(te, 3) + 0.000086 / pow(te, 5)
        } else if e > -0.575 {
            arcsec = 1_735 + e * (-518.2 + e * (103.4 + e * (-12.79 + e * 0.711)))
        } else {
            arcsec = -20.772 / te
        }
        return arcsec / 3_600
    }

    // MARK: - API pública

    /// Posición del sol en `date` para (latitud, longitud) en grados (longitud este positiva).
    public static func position(at date: Date, latitude: Double, longitude: Double) -> SolarPosition {
        let (decl, eot) = sunCoordinates(julianDay: julianDay(date))
        let ha = hourAngle(at: date, longitude: longitude, equationOfTime: eot)
        let phi = latitude * d2r, d = decl * d2r, h = ha * d2r
        let sinEl = sin(phi) * sin(d) + cos(phi) * cos(d) * cos(h)
        let geo = asin(min(1, max(-1, sinEl))) * r2d
        // Meeus 13.5: azimut desde el sur hacia el oeste; +180 lo refiere al norte.
        let az = normalize360(atan2(sin(h), cos(h) * sin(phi) - tan(d) * cos(phi)) * r2d + 180)
        return SolarPosition(azimuth: az,
                             elevation: geo + refraction(geometricElevation: geo),
                             geometricElevation: geo,
                             declination: decl,
                             equationOfTime: eot)
    }

    /// Mediodía solar (tránsito) más cercano a `date`.
    public static func solarNoon(near date: Date, longitude: Double) -> Date {
        var t = date
        for _ in 0..<4 {
            let (_, eot) = sunCoordinates(julianDay: julianDay(t))
            let ha = hourAngle(at: t, longitude: longitude, equationOfTime: eot)
            t = t.addingTimeInterval(-ha / 15 * 3_600)
        }
        return t
    }

    /// Instante en que la elevación GEOMÉTRICA cruza `elevation` antes (rising) o después del mediodía solar.
    /// nil si ese día el sol no alcanza esa elevación (o nunca baja de ella).
    public static func crossing(elevation h0: Double, rising: Bool, solarNoon: Date,
                                latitude: Double, longitude: Double) -> Date? {
        var t = solarNoon
        for i in 0..<6 {
            let (decl, eot) = sunCoordinates(julianDay: julianDay(t))
            let phi = latitude * d2r, d = decl * d2r
            var cosH = (sin(h0 * d2r) - sin(phi) * sin(d)) / (cos(phi) * cos(d))
            if cosH > 1 || cosH < -1 {
                if i == 0 { return nil }
                cosH = min(1, max(-1, cosH))
            }
            let h = acos(cosH) * r2d
            let target = rising ? -h : h
            let ha = hourAngle(at: t, longitude: longitude, equationOfTime: eot)
            t = t.addingTimeInterval(normalize180(target - ha) / 15 * 3_600)
        }
        return t
    }

    /// Todos los eventos del día local que contiene `date`.
    public static func day(containing date: Date, latitude: Double, longitude: Double,
                           timeZone: TimeZone, thresholds: SolarThresholds = .standard) -> SolarDay {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let start = cal.startOfDay(for: date)
        let clockNoon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: start) ?? start.addingTimeInterval(43_200)
        let noon = solarNoon(near: clockNoon, longitude: longitude)

        func cross(_ h: Double, _ rising: Bool) -> Date? {
            crossing(elevation: h, rising: rising, solarNoon: noon, latitude: latitude, longitude: longitude)
        }

        let noonPos = position(at: noon, latitude: latitude, longitude: longitude)
        let sunrise = cross(sunriseElevation, true)
        let sunset = cross(sunriseElevation, false)

        // Golden hour: [goldenLower, goldenUpper]. Si el sol no supera goldenUpper en todo el día,
        // la golden hour es un único intervalo (amanecer dorado → atardecer dorado).
        let gLowRise = cross(thresholds.goldenLower, true), gLowSet = cross(thresholds.goldenLower, false)
        let gUpRise = cross(thresholds.goldenUpper, true), gUpSet = cross(thresholds.goldenUpper, false)
        var goldenMorning: DateInterval?
        var goldenEvening: DateInterval?
        if let a = gLowRise, let b = gUpRise {
            goldenMorning = interval(a, b)
            if let c = gUpSet, let d = gLowSet { goldenEvening = interval(c, d) }
        } else if let a = gLowRise, let d = gLowSet, noonPos.geometricElevation < thresholds.goldenUpper {
            goldenMorning = interval(a, d)
        }

        let bLowRise = cross(thresholds.blueLower, true), bLowSet = cross(thresholds.blueLower, false)
        let blueMorning = (bLowRise != nil && gLowRise != nil) ? interval(bLowRise!, gLowRise!) : nil
        let blueEvening = (gLowSet != nil && bLowSet != nil) ? interval(gLowSet!, bLowSet!) : nil

        // Clasificación polar: sin orto/ocaso; el signo de la elevación al mediodía decide.
        let noRiseSet = sunrise == nil && sunset == nil
        return SolarDay(startOfDay: start, timeZone: timeZone, solarNoon: noon,
                        noonElevation: noonPos.elevation,
                        sunrise: sunrise, sunset: sunset,
                        civilDawn: cross(civilElevation, true), civilDusk: cross(civilElevation, false),
                        nauticalDawn: cross(nauticalElevation, true), nauticalDusk: cross(nauticalElevation, false),
                        astronomicalDawn: cross(astronomicalElevation, true),
                        astronomicalDusk: cross(astronomicalElevation, false),
                        goldenHourMorning: goldenMorning, goldenHourEvening: goldenEvening,
                        blueHourMorning: blueMorning, blueHourEvening: blueEvening,
                        isPolarDay: noRiseSet && noonPos.geometricElevation > sunriseElevation,
                        isPolarNight: noRiseSet && noonPos.geometricElevation <= sunriseElevation)
    }

    /// Trayectoria del día local (00:00 → 24:00) muestreada cada `stepMinutes` (debe dividir 60).
    public static func path(for date: Date, latitude: Double, longitude: Double, timeZone: TimeZone,
                            stepMinutes: Int = 10, thresholds: SolarThresholds = .standard) -> [SunPathPoint] {
        precondition(stepMinutes > 0 && 60 % stepMinutes == 0, "stepMinutes debe dividir 60")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let start = cal.startOfDay(for: date)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        var points: [SunPathPoint] = []
        var t = start
        while t < end {
            let pos = position(at: t, latitude: latitude, longitude: longitude)
            let comps = cal.dateComponents([.hour, .minute], from: t)
            let isHour = comps.minute == 0
            points.append(SunPathPoint(date: t, position: pos,
                                       phase: LightPhase(geometricElevation: pos.geometricElevation, thresholds: thresholds),
                                       isHourMark: isHour, hour: isHour ? comps.hour : nil))
            t = t.addingTimeInterval(TimeInterval(stepMinutes * 60))
        }
        return points
    }

    // MARK: - Utilidades

    static func normalize360(_ x: Double) -> Double {
        let r = x.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    static func normalize180(_ x: Double) -> Double {
        let r = normalize360(x)
        return r >= 180 ? r - 360 : r
    }

    private static func interval(_ a: Date, _ b: Date) -> DateInterval? {
        b >= a ? DateInterval(start: a, end: b) : nil
    }
}
