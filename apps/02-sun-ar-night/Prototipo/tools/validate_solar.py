#!/usr/bin/env python3
"""
Validación del algoritmo de SolarEngine.swift (port 1:1 a Python, solo stdlib).

Compara contra:
  1. Vectores de referencia publicados (hard-coded, no requieren red):
     - Meeus, "Astronomical Algorithms" 2ª ed., ej. 25.a (declinación aparente) y 28.a (ecuación del tiempo)
       para 1992-10-13 00:00 TD.
     - Ejemplo de prueba de NREL SPA (spa_tester.c / NREL/TP-560-34302): 2003-10-17 12:30:30 MST (UTC-7),
       lat 39.742476, lon -105.1786 -> cénit topocéntrico 50.11162°, azimut 194.34024°.
  2. Si `pvlib` está instalado (pip install pvlib), el algoritmo NREL SPA (precisión ±0.0003°) en una
     rejilla de fechas/lugares (Madrid, Tromsø, Sídney, Quito, Los Ángeles), y amanecer/ocaso SPA.

Uso:  python3 tools/validate_solar.py
Salida: tabla de errores y código de salida 0 si todo está dentro de tolerancia.
"""
import math
import warnings
import sys
from datetime import datetime, timedelta, timezone

D2R = math.pi / 180.0
R2D = 180.0 / math.pi


def _norm360(x):
    x = math.fmod(x, 360.0)
    return x + 360.0 if x < 0 else x


def _norm180(x):
    x = _norm360(x)
    return x - 360.0 if x >= 180.0 else x


# ---------------------------------------------------------------- núcleo (igual que SolarEngine.swift)

def julian_day(dt_utc):
    return dt_utc.timestamp() / 86400.0 + 2440587.5


def sun_coordinates(jd):
    """Devuelve (declinación°, ecuación del tiempo en minutos). Algoritmo NOAA (Meeus simplificado)."""
    t = (jd - 2451545.0) / 36525.0
    l0 = _norm360(280.46646 + t * (36000.76983 + t * 0.0003032))
    m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
    e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
    mr = m * D2R
    c = (math.sin(mr) * (1.914602 - t * (0.004817 + 0.000014 * t))
         + math.sin(2 * mr) * (0.019993 - 0.000101 * t)
         + math.sin(3 * mr) * 0.000289)
    true_long = l0 + c
    omega = (125.04 - 1934.136 * t) * D2R
    app_long = true_long - 0.00569 - 0.00478 * math.sin(omega)
    mean_obliq = 23.0 + (26.0 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60.0) / 60.0
    obliq = mean_obliq + 0.00256 * math.cos(omega)
    decl = math.asin(math.sin(obliq * D2R) * math.sin(app_long * D2R)) * R2D
    y = math.tan(obliq * D2R / 2.0) ** 2
    l0r = l0 * D2R
    eot = 4.0 * R2D * (y * math.sin(2 * l0r) - 2 * e * math.sin(mr)
                       + 4 * e * y * math.sin(mr) * math.cos(2 * l0r)
                       - 0.5 * y * y * math.sin(4 * l0r) - 1.25 * e * e * math.sin(2 * mr))
    return decl, eot


def hour_angle(dt_utc, lon, eot):
    minutes = dt_utc.hour * 60 + dt_utc.minute + (dt_utc.second + dt_utc.microsecond / 1e6) / 60.0
    tst = minutes + eot + 4.0 * lon  # tiempo solar verdadero (min)
    return _norm180(tst / 4.0 - 180.0)


def refraction(elev):
    """Corrección de refracción NOAA (grados) a partir de la elevación geométrica."""
    if elev > 85.0:
        return 0.0
    te = math.tan(elev * D2R)
    if elev > 5.0:
        r = 58.1 / te - 0.07 / te ** 3 + 0.000086 / te ** 5
    elif elev > -0.575:
        r = 1735.0 + elev * (-518.2 + elev * (103.4 + elev * (-12.79 + elev * 0.711)))
    else:
        r = -20.772 / te
    return r / 3600.0


def position(dt_utc, lat, lon):
    """(azimut° desde el norte, elevación aparente°, elevación geométrica°)."""
    decl, eot = sun_coordinates(julian_day(dt_utc))
    ha = hour_angle(dt_utc, lon, eot)
    phi, d, h = lat * D2R, decl * D2R, ha * D2R
    sin_el = math.sin(phi) * math.sin(d) + math.cos(phi) * math.cos(d) * math.cos(h)
    geo = math.asin(max(-1.0, min(1.0, sin_el))) * R2D
    az = _norm360(math.atan2(math.sin(h), math.cos(h) * math.sin(phi) - math.tan(d) * math.cos(phi)) * R2D + 180.0)
    return az, geo + refraction(geo), geo


def solar_noon(local_noon_guess_utc, lon):
    t = local_noon_guess_utc
    for _ in range(4):
        _, eot = sun_coordinates(julian_day(t))
        ha = hour_angle(t, lon, eot)
        t = t - timedelta(hours=ha / 15.0)
    return t


def crossing(noon_utc, lat, lon, h0, rising):
    """Instante en que la elevación geométrica cruza h0 (por la mañana si rising)."""
    t = noon_utc
    for i in range(6):
        decl, eot = sun_coordinates(julian_day(t))
        phi, d = lat * D2R, decl * D2R
        cos_h = (math.sin(h0 * D2R) - math.sin(phi) * math.sin(d)) / (math.cos(phi) * math.cos(d))
        if cos_h > 1.0 or cos_h < -1.0:
            if i == 0:
                return None
            cos_h = max(-1.0, min(1.0, cos_h))
        target = -math.acos(cos_h) * R2D if rising else math.acos(cos_h) * R2D
        ha = hour_angle(t, lon, eot)
        t = t + timedelta(hours=_norm180(target - ha) / 15.0)
    return t


def local_noon_guess(y, mo, d, utc_offset_h):
    return datetime(y, mo, d, 12, tzinfo=timezone.utc) - timedelta(hours=utc_offset_h)


# ---------------------------------------------------------------- pruebas

FAILS = []


def check(name, got, ref, tol, unit):
    err = got - ref
    ok = abs(err) <= tol
    if not ok:
        FAILS.append(name)
    print(f"{'OK ' if ok else 'FAIL'} {name:<55} calc={got:12.5f} ref={ref:12.5f} err={err:+.5f}{unit} (tol {tol}{unit})")


def published_vectors():
    print("== Vectores publicados ==")
    # Meeus ej. 25.a/28.a: 1992-10-13 0h TD (TD≈UT+59 s; ignorado, efecto < 0.0001°).
    jd = 2448908.5
    decl, eot = sun_coordinates(jd)
    check("Meeus 25.a declinación aparente (−7°47′06″)", decl, -(7 + 47 / 60 + 6 / 3600), 0.01, "°")
    check("Meeus 28.a ecuación del tiempo (13m42.6s)", eot, 13 + 42.6 / 60, 0.05, " min")
    # NREL SPA test (spa_tester.c): incluye refracción con P=820 mbar, T=11°C. La fórmula NOAA asume
    # atmósfera estándar -> diferencia esperable ~0.005°.
    dt = datetime(2003, 10, 17, 19, 30, 30, tzinfo=timezone.utc)  # 12:30:30 UTC-7
    az, el, _ = position(dt, 39.742476, -105.1786)
    check("NREL SPA ejemplo: cénit topocéntrico 50.11162°", 90 - el, 50.11162, 0.02, "°")
    check("NREL SPA ejemplo: azimut 194.34024°", az, 194.34024, 0.02, "°")


def against_pvlib():
    try:
        import pandas as pd
        import pvlib
    except ImportError:
        print("\n(pvlib no instalado: se omite la comparación masiva con NREL SPA)")
        return
    print("\n== Comparación con NREL SPA (pvlib", pvlib.__version__, ") ==")
    places = {
        "Madrid": (40.4168, -3.7038, "Europe/Madrid"),
        "Tromsø": (69.6492, 18.9553, "Europe/Oslo"),
        "Sídney": (-33.8688, 151.2093, "Australia/Sydney"),
        "Quito": (-0.1807, -78.4678, "America/Guayaquil"),
        "Los Ángeles": (34.0522, -118.2437, "America/Los_Angeles"),
    }
    max_az = max_el = max_sep = 0.0
    n = 0
    for name, (lat, lon, tz) in places.items():
        times = pd.date_range("2024-01-01", "2026-12-31", freq="37h", tz="UTC")
        spa = pvlib.solarposition.spa_python(times, lat, lon, altitude=0, pressure=101325, temperature=10)
        for ts, row in spa.iterrows():
            az, el, geo = position(ts.to_pydatetime(), lat, lon)
            ref_el = row["apparent_elevation"]
            if ref_el < 2.0:  # cerca del horizonte la refracción domina; se evalúa en el bloque de cruces
                continue
            n += 1
            max_el = max(max_el, abs(el - ref_el))
            max_sep = max(max_sep, angular_sep(az, el, row["azimuth"], ref_el))
            if ref_el < 80.0:  # cerca del cénit el azimut es inestable (se mide la separación angular)
                max_az = max(max_az, abs(_norm180(az - row["azimuth"])))
    check(f"Máx. |Δ elevación| vs SPA ({n} muestras, el>2°)", max_el, 0.0, 0.03, "°")
    # el error de azimut se amplifica ~1/cos(elev): se exige 0.06° y lo relevante es la separación angular
    check(f"Máx. |Δ azimut| vs SPA (el<80°)", max_az, 0.0, 0.06, "°")
    check(f"Máx. separación angular sol calc vs SPA", max_sep, 0.0, 0.03, "°")

    print("\n== Cruces de elevación (orto, ocaso, golden/blue, crepúsculos) ==")
    print("   Criterio: la elevación GEOMÉTRICA de NREL SPA en el instante calculado debe ser el umbral ±0.02°")
    print("   (Δt informativo vs pvlib.sun_rise_set_transit_spa; ese método usa el día UTC, por eso puede")
    print("    discrepar ~1 min cuando el evento cae en otro día UTC, p. ej. ocaso en Los Ángeles.)")
    cases = [("Madrid", 2025, 6, 21, 2), ("Madrid", 2025, 12, 21, 1), ("Madrid", 2025, 3, 20, 1),
             ("Sídney", 2025, 6, 21, 10), ("Los Ángeles", 2025, 11, 1, -7), ("Quito", 2025, 9, 23, -5),
             ("Tromsø", 2025, 4, 10, 2)]
    max_dev = 0.0
    for name, y, mo, d, off in cases:
        lat, lon, tz = places[name]
        noon = solar_noon(local_noon_guess(y, mo, d, off), lon)
        rs = pvlib.solarposition.sun_rise_set_transit_spa(pd.DatetimeIndex([pd.Timestamp(y, mo, d, tz=tz)]), lat, lon)
        refs = {("orto", -0.833): rs["sunrise"].iloc[0], ("ocaso", -0.833): rs["sunset"].iloc[0]}
        events = [("mediodía", None, noon)]
        for h0 in (-0.833, 6.0, -4.0, -6.0, -12.0, -18.0):
            for rising in (True, False):
                t = crossing(noon, lat, lon, h0, rising)
                if t is not None:
                    events.append((("orto" if rising else "ocaso") if h0 == -0.833 else f"{'sube' if rising else 'baja'} {h0:+g}°", h0, t))
        for label, h0, t in events:
            ts = pd.DatetimeIndex([pd.Timestamp(t)])
            sp = pvlib.solarposition.spa_python(ts, lat, lon)
            if h0 is None:  # mediodía: el azimut debe ser 180 (o 0 al sur del ecuador solar)
                dev = 0.0
                extra = f"elev SPA {sp['apparent_elevation'].iloc[0]:6.2f}°"
            else:
                dev = abs(sp["elevation"].iloc[0] - h0)
                max_dev = max(max_dev, dev)
                extra = f"elev geom SPA {sp['elevation'].iloc[0]:+8.3f}° (umbral {h0:+.3f}°)"
            ref = refs.get((label, h0))
            dt_info = f"  Δt vs SPA rise/set {((t - ref.to_pydatetime()).total_seconds() / 60):+.2f} min" if ref is not None else ""
            if label in ("orto", "ocaso", "mediodía"):
                local = (t + timedelta(hours=off)).strftime("%H:%M:%S")
                print(f"   {name:<11} {y}-{mo:02d}-{d:02d} {label:<9} {local} (UTC{off:+d})  {extra}{dt_info}")
    check("Máx. |Δ elevación SPA en los cruces calculados|", max_dev, 0.0, 0.02, "°")


def angular_sep(az1, el1, az2, el2):
    a1, e1, a2, e2 = az1 * D2R, el1 * D2R, az2 * D2R, el2 * D2R
    c = math.sin(e1) * math.sin(e2) + math.cos(e1) * math.cos(e2) * math.cos(a1 - a2)
    return math.acos(max(-1.0, min(1.0, c))) * R2D


def madrid_solstice_summary():
    print("\n== Madrid, solsticio de verano 2025-06-21 (CEST, UTC+2) ==")
    lat, lon, off = 40.4168, -3.7038, 2
    noon = solar_noon(local_noon_guess(2025, 6, 21, off), lon)
    fmt = lambda t: (t + timedelta(hours=off)).strftime("%H:%M") if t else "—"
    ev = {
        "Amanecer (−0.833°)": crossing(noon, lat, lon, -0.833, True),
        "Ocaso (−0.833°)": crossing(noon, lat, lon, -0.833, False),
        "Mediodía solar": noon,
        "Golden hour tarde: +6°": crossing(noon, lat, lon, 6, False),
        "Golden hour tarde: −4° (= inicio blue hour)": crossing(noon, lat, lon, -4, False),
        "Blue hour tarde fin: −6° (= fin crepúsculo civil)": crossing(noon, lat, lon, -6, False),
        "Fin crepúsculo náutico (−12°)": crossing(noon, lat, lon, -12, False),
        "Fin crepúsculo astronómico (−18°)": crossing(noon, lat, lon, -18, False),
    }
    for k, v in ev.items():
        print(f"   {k:<50} {fmt(v)}")
    _, el_noon, _ = position(noon, lat, lon)
    print(f"   Elevación aparente al mediodía: {el_noon:.2f}°  (teórico 90−40.42+23.44 ≈ 73.0°)")
    check("Madrid solsticio: elevación máxima ~73.03°", el_noon, 90 - 40.4168 + 23.4385, 0.05, "°")


if __name__ == "__main__":
    warnings.filterwarnings("ignore")
    published_vectors()
    against_pvlib()
    madrid_solstice_summary()
    print("\nRESULTADO:", "TODO OK" if not FAILS else f"{len(FAILS)} FALLOS: {FAILS}")
    sys.exit(1 if FAILS else 0)
