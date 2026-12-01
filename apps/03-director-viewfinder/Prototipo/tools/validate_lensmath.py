#!/usr/bin/env python3
"""Réplica 1:1 en Python de LensMath.swift para validar la matemática sin Xcode.

Uso:  python3 tools/validate_lensmath.py
Sale con código 0 si todos los casos pasan. Los valores esperados son los mismos
que usan los tests XCTest (DirectorViewfinderTests/LensMathTests.swift).
"""
import math
import sys

FF_DIAG = math.hypot(36.0, 24.0)


def aov(d, f):
    return math.degrees(2 * math.atan(d / (2 * f)))


def focal_for_angle(a, d):
    return d / (2 * math.tan(math.radians(a) / 2))


def crop_factor(w, h):
    return FF_DIAG / math.hypot(w, h)


def fov(w, h, f, squeeze=1.0):
    ew = w * squeeze
    return {
        "h": aov(ew, f),
        "v": aov(h, f),
        "d": aov(math.hypot(ew, h), f),
        "aspect": ew / h,
    }


def phone_vfov(hfov, aspect):
    return math.degrees(2 * math.atan(math.tan(math.radians(hfov) / 2) / aspect))


def solve(tH, tV, lens):
    pH = math.tan(math.radians(lens["h"]) / 2)
    pV = pH / lens["aspect"]
    th = math.tan(math.radians(tH) / 2)
    tv = math.tan(math.radians(tV) / 2)
    ideal = min(pH / th, pV / tv)
    zoom = min(max(ideal, lens["min"]), lens["max"])
    return {
        "id": lens["id"],
        "zoom": zoom,
        "fw": th * zoom / pH,
        "fh": tv * zoom / pV,
        "out": ideal < lens["min"] - 1e-9,
        "max": ideal > lens["max"] + 1e-9,
    }


def choose(tH, tV, lenses):
    sols = [(l, solve(tH, tV, l)) for l in lenses]
    fitting = [s for s in sols if not s[1]["out"]]
    if fitting:
        return min(fitting, key=lambda s: s[0]["h"])[1]
    return max(sols, key=lambda s: s[0]["h"])[1]


def delivery_fraction(capture, delivery):
    return (1.0, capture / delivery) if delivery >= capture else (delivery / capture, 1.0)


FAILS = []


def check(name, got, exp, tol=0.01):
    ok = abs(got - exp) <= tol
    print(f"{'OK ' if ok else 'FAIL'} {name}: {got:.4f} (esperado {exp} ± {tol})")
    if not ok:
        FAILS.append(name)


def check_bool(name, got, exp):
    ok = got == exp
    print(f"{'OK ' if ok else 'FAIL'} {name}: {got} (esperado {exp})")
    if not ok:
        FAILS.append(name)


# --- Casos conocidos (referencias publicadas) ---
f = fov(36, 24, 50)
check("50mm FF horizontal", f["h"], 39.60, 0.01)          # valor de libro: 39.6°
check("50mm FF vertical", f["v"], 26.99, 0.01)
check("50mm FF diagonal", f["d"], 46.79, 0.01)            # 46.8° en tablas de Canon/Nikon
check("35mm S35 (24.89) horizontal", aov(24.89, 35), 39.14, 0.01)
check("24mm FF horizontal", aov(36, 24), 73.74, 0.01)
check("Focal para 39.6° en FF", focal_for_angle(39.5978, 36), 50.0, 0.01)
check("Crop factor S35 3-perf 24.89x14", crop_factor(24.89, 14.0), 1.515, 0.002)
check("Crop factor M4/3 17.3x13", crop_factor(17.3, 13.0), 2.0, 0.01)
check("Crop factor APS-C 23.5x15.6", crop_factor(23.5, 15.6), 1.534, 0.002)
# Anamórfico 2x, 50 mm sobre 2.8K 4:3 ALEXA Mini (23.76 x 17.82)
a = fov(23.76, 17.82, 50, 2.0)
check("Anamorfico 2x 50mm H", a["h"], 50.83, 0.01)
check("Anamorfico 2x aspect desqueeze", a["aspect"], 2.667, 0.001)
# Sirui 1.33x 35 mm en APS-C 23.5x15.6 -> FF equivalente horizontal
check("Sirui 1.33x 35mm equivalente H FF", 35 * 36 / (23.5 * 1.33), 40.31, 0.01)

# --- Encaje en el móvil ---
uw = {"id": "uw", "h": 106.0, "aspect": 4 / 3, "min": 1.0, "max": 10.0}
wide = {"id": "wide", "h": 70.0, "aspect": 4 / 3, "min": 1.0, "max": 10.0}
tele = {"id": "tele", "h": 17.0, "aspect": 4 / 3, "min": 1.0, "max": 10.0}
lenses = [uw, wide, tele]

check("Vertical FOV movil (70°, 4:3)", phone_vfov(70.0, 4 / 3), 55.41, 0.01)

s = solve(f["h"], f["v"], wide)
check("Zoom 50mm FF en gran angular 70°", s["zoom"], 1.9450, 0.001)
check("Recuadro ancho (fraccion)", s["fw"], 1.0, 1e-6)
check("Recuadro alto (fraccion)", s["fh"], 0.8889, 0.001)
check_bool("50mm FF no fuera de rango", s["out"], False)

c = choose(f["h"], f["v"], lenses)
check_bool("chooseLens 50mm FF -> wide", c["id"], "wide")
c = choose(aov(36, 200), aov(24, 200), lenses)
check_bool("chooseLens 200mm FF -> tele", c["id"], "tele")
check("Zoom 200mm FF en tele 17°", c["zoom"], 1.6606, 0.001)
c = choose(aov(36, 18), aov(24, 18), lenses)
check_bool("chooseLens 18mm FF -> uw", c["id"], "uw")
c = choose(aov(36, 12), aov(24, 12), lenses)
check_bool("12mm FF (112.6°) fuera de rango", c["out"], True)
check_bool("12mm FF devuelve la mas ancha", c["id"], "uw")
check("12mm FF zoom = min", c["zoom"], 1.0, 1e-9)
check("12mm FF recuadro > 1", c["fw"], 1.1303, 0.001)
c = choose(aov(36, 2000), aov(24, 2000), lenses)
check_bool("2000mm excede zoom max", c["max"], True)

# --- Máscaras de entrega ---
w, h = delivery_fraction(16 / 9, 2.39)
check("2.39 dentro de 16:9 alto", h, 0.7438, 0.001)
w, h = delivery_fraction(16 / 9, 9 / 16)
check("9:16 dentro de 16:9 ancho", w, 0.3164, 0.001)
w, h = delivery_fraction(1.5, 1.85)
check("1.85 dentro de 3:2 alto", h, 0.8108, 0.001)

# --- Tabla informativa: límite más ancho simulable con ultra GA de ~106° ---
print("\nFocal minima simulable (H) con ultra gran angular de 106° de FOV horizontal:")
for name, wmm in [("Full frame 36", 36.0), ("LF 36.70", 36.70), ("S35 24.89", 24.89), ("M4/3 17.3", 17.3), ("VV 40.96", 40.96)]:
    print(f"  {name:>14}: {focal_for_angle(106.0, wmm):5.2f} mm")
print("Focal minima simulable sin ultra GA (gran angular de 70°):")
for name, wmm in [("Full frame 36", 36.0), ("S35 24.89", 24.89)]:
    print(f"  {name:>14}: {focal_for_angle(70.0, wmm):5.2f} mm")

print()
if FAILS:
    print(f"{len(FAILS)} FALLOS: {FAILS}")
    sys.exit(1)
print("Todas las comprobaciones de LensMath pasan.")
