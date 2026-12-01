#!/usr/bin/env python3
"""Valida DirectorViewfinder/Resources/database.json: JSON válido, esquema y coherencia física.

Uso:  python3 tools/validate_database.py [ruta/a/database.json]
Errores -> código de salida 1. Avisos (WARN) no rompen la validación.
"""
import json
import math
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PATH = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "DirectorViewfinder/Resources/database.json"
VALID_SQUEEZE = {1.0, 1.25, 1.3, 1.33, 1.5, 1.55, 1.6, 1.65, 1.8, 2.0}

errors, warnings = [], []


def err(msg):
    errors.append(msg)


def warn(msg):
    warnings.append(msg)


with open(PATH, encoding="utf-8") as fh:
    db = json.load(fh)  # lanza si el JSON no es válido

if db.get("schemaVersion") != 1:
    err("schemaVersion debe ser 1")

cams = db.get("cameras", [])
lenses = db.get("lenses", [])
ids = set()

for cam in cams:
    cid = cam.get("id")
    for key in ("id", "brand", "model", "category", "sensorWidthMM", "sensorHeightMM", "verified", "modes"):
        if key not in cam:
            err(f"{cid}: falta '{key}'")
    if cid in ids:
        err(f"id de cámara duplicado: {cid}")
    ids.add(cid)
    sw, sh = cam["sensorWidthMM"], cam["sensorHeightMM"]
    if not (5 <= sw <= 60 and 3 <= sh <= 45):
        err(f"{cid}: sensor {sw}x{sh} fuera de rango razonable")
    if not cam["modes"]:
        err(f"{cid}: sin modos")
    mids = set()
    for m in cam["modes"]:
        mid = f"{cid}/{m.get('id')}"
        if m["id"] in mids:
            err(f"{mid}: id de modo duplicado")
        mids.add(m["id"])
        w, h = m["widthMM"], m["heightMM"]
        rw, rh = m["resolution"]["width"], m["resolution"]["height"]
        if not isinstance(m.get("verified"), bool):
            err(f"{mid}: 'verified' debe ser booleano")
        if w <= 0 or h <= 0 or rw <= 0 or rh <= 0:
            err(f"{mid}: dimensiones no positivas")
            continue
        # El modo no puede usar más sensor del que hay (tolerancia 0.5 mm), salvo la cámara genérica.
        if cam["category"] != "generic" and (w > sw + 0.5 or h > sh + 0.5):
            err(f"{mid}: área {w}x{h} mayor que el sensor {sw}x{sh}")
        # Aspecto en mm vs aspecto en píxeles (fotositos cuadrados) -> tolerancia 3 %.
        a_mm, a_px = w / h, rw / rh
        if abs(a_mm / a_px - 1) > 0.03:
            err(f"{mid}: aspecto mm {a_mm:.3f} != aspecto px {a_px:.3f}")
        # Pitch aparente plausible (2-9 µm) si no es un modo escalado.
        pitch_um = w / rw * 1000
        if not m.get("scaled") and cam["category"] != "generic" and not (2.0 <= pitch_um <= 9.0):
            warn(f"{mid}: pitch aparente {pitch_um:.2f} µm poco plausible (¿marcar scaled?)")

lids = set()
for ln in lenses:
    lid = ln.get("id")
    for key in ("id", "brand", "name", "kind", "squeeze", "verified", "coverage", "imageCircleMM"):
        if key not in ln:
            err(f"{lid}: falta '{key}'")
    if lid in lids:
        err(f"id de lente duplicado: {lid}")
    lids.add(lid)
    if ln["squeeze"] not in VALID_SQUEEZE:
        err(f"{lid}: squeeze {ln['squeeze']} no estándar")
    if ln["kind"] == "prime":
        fl = ln.get("focalLengths") or []
        if not fl:
            err(f"{lid}: prime sin focalLengths")
        if fl != sorted(fl) or len(set(fl)) != len(fl):
            err(f"{lid}: focales no ordenadas o repetidas")
        if any(not (4 <= f <= 1200) for f in fl):
            err(f"{lid}: focal fuera de rango 4-1200 mm")
    elif ln["kind"] == "zoom":
        r = ln.get("focalRange") or {}
        if not (0 < r.get("min", 0) < r.get("max", 0) <= 1200):
            err(f"{lid}: focalRange inválido {r}")
    else:
        err(f"{lid}: kind desconocido {ln['kind']}")
    ic = ln["imageCircleMM"]
    if ic and not (15 <= ic <= 70):
        err(f"{lid}: imageCircleMM {ic} fuera de rango")

real_cams = [c for c in cams if c["category"] != "generic"]
modes = sum(len(c["modes"]) for c in cams)
verified_modes = sum(1 for c in cams for m in c["modes"] if m["verified"])
focals = sum(len(l.get("focalLengths", [])) for l in lenses if l["kind"] == "prime")

# Cobertura: qué combinaciones típicas viñetearían (informativo).
ff_vignette = []
for ln in lenses:
    ic = ln["imageCircleMM"]
    if ic and math.hypot(36.0, 24.0) > ic + 0.05:
        ff_vignette.append(ln["id"])

print(f"Fichero: {PATH}")
print(f"Cámaras reales: {len(real_cams)} (+{len(cams) - len(real_cams)} entrada(s) de formatos genéricos)")
print(f"Modos de grabación: {modes} (verificados: {verified_modes})")
print(f"Objetivos/sets: {len(lenses)} ({sum(1 for l in lenses if l['kind']=='prime')} sets de fijos con {focals} focales, "
      f"{sum(1 for l in lenses if l['kind']=='zoom')} zooms)")
print(f"Anamórficos: {[l['id'] for l in lenses if l['squeeze'] > 1]}")
print(f"Ópticas que viñetearían en full frame 36x24: {ff_vignette}")
for w in warnings:
    print("WARN", w)
for e in errors:
    print("ERROR", e)
if errors:
    print(f"\n{len(errors)} errores")
    sys.exit(1)
print("\nBase de datos válida y coherente.")
