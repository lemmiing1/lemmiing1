# Prototipo «Sol AR Noche» (SwiftUI + ARKit/SceneKit + Core Image)

Prototipo mínimo de la App 2: trayectoria del sol en realidad aumentada, horas clave
(golden/blue hour, crepúsculos) y simulación nocturna (day-for-night) del mismo plano.

> **Estado:** escrito y revisado a mano, **sin compilar** (el entorno donde se generó no tiene Xcode).
> El algoritmo solar sí está validado numéricamente contra NREL SPA (ver más abajo).
> Espera algún ajuste menor de compilación la primera vez.

## Requisitos

- macOS con Xcode 15 o posterior (Swift 5.9+), iOS 17+.
- iPhone con ARKit (A12 o posterior). La AR **no funciona en el simulador**; la pestaña «Noche» sí.
- LiDAR opcional (iPhone Pro): activa la atenuación por distancia en la simulación nocturna.

## Generar y abrir

```bash
brew install xcodegen
cd Prototipo
xcodegen generate
open SunARNight.xcodeproj
```

1. En *Signing & Capabilities* elige tu equipo (o pon `DEVELOPMENT_TEAM` en `project.yml`).
2. Ejecuta en un iPhone físico (⌘R). Tests: ⌘U (esquema `SunARNight`).

Tests del motor solar sin simulador (Foundation puro, también en Linux):

```bash
cd Prototipo
swift test
```

Validación numérica del algoritmo (Python, solo stdlib; con `pip install pvlib` compara además con NREL SPA):

```bash
python3 tools/validate_solar.py
```

## Estructura

```
Prototipo/
├── project.yml                 # XcodeGen (iOS 17, SwiftUI, Info.plist con permisos)
├── Package.swift               # solo para `swift test` del SolarEngine
├── SunARNight/
│   ├── App/        SunARNightApp.swift (TabView, AppState), LocationProvider.swift
│   ├── Solar/      SolarEngine.swift      ← puro Foundation: posición, orto/ocaso, golden/blue, trayectoria
│   ├── AR/         ARSunController.swift (ARKit .gravityAndHeading + SceneKit), ARSunPathView.swift (pantalla)
│   ├── Night/      NightSimulator.swift (protocolo + NightLook), CoreImageNightSimulator.swift,
│   │               CloudNightSimulator.swift (stub documentado), NightSimulatorView.swift (antes/después)
│   ├── Persistence/ ScoutSpot.swift (SwiftData + lista)
│   └── UI/         SunTimesPanel.swift
├── SunARNightTests/SolarEngineTests.swift   # XCTest con referencias NREL SPA / Meeus
└── tools/validate_solar.py                  # port 1:1 del algoritmo + comparación SPA
```

## Qué hace

- **Sol AR:** sesión `ARWorldTrackingConfiguration` con `worldAlignment = .gravityAndHeading`
  (−Z = norte). Dibuja la trayectoria del día (puntos cada 10 min coloreados por fase: blanco día,
  naranja golden, azul blue hour), marcas horarias con etiqueta, el sol en la hora elegida,
  horizonte y N/E/S/O. Se puede cambiar fecha y hora.
- **Calibrar con el sol:** centra el sol real en la retícula y pulsa: corrige el error de brújula
  (típico ±5–20°) rotando la trayectoria. Si ARKit falla por la brújula, cae a `.gravity` y pide calibrar.
- **Panel:** amanecer, ocaso, mediodía solar (y elevación máxima), golden/blue hour de mañana y tarde,
  fin de crepúsculo civil y náutico. Avisa si la precisión de la brújula es mala.
- **Simular noche:** captura el fotograma de cámara limpio (+ profundidad LiDAR si existe) y lo abre en la
  pestaña Noche. También se puede elegir cualquier foto.
- **Noche (on-device):** cadena Core Image: `CIExposureAdjust` → `CITemperatureAndTint` («balance
  tungsteno») → `CIColorMatrix` (Purkinje/luna) → `CIColorControls` → oscurecer cielo
  (`CIBlendWithMask` con máscara Core ML opcional o degradado `CILinearGradient`) → caída por
  distancia (LiDAR) → estrellas opcionales (`CIRandomGenerator` umbralizado) → `CIVignette` → grano
  (`CISoftLightBlendMode` + `CIDissolveTransition`). Comparador antes/después con cortinilla.
- **IA premium (stub):** `CloudNightSimulator` construye la petición a un backend propio (nunca claves en la app);
  documenta las llamadas a fal.ai (FLUX.1 Kontext), Gemini 2.5 Flash Image y OpenAI Images. Sin configurar
  lanza `notConfigured`.
- **Localizaciones:** guarda coordenadas, fecha planificada, calibración y azimut de cámara (SwiftData).

## Qué falta (para el MVP)

- Compilar y probar en dispositivo; verificar el sentido de `CITemperatureAndTint` y el signo de la calibración.
- Zona horaria del lugar (no del dispositivo) con `CLGeocoder` → `placemark.timeZone`.
- Planificar desde un mapa (MapKit) sin estar en el sitio; vista 2D/brújula de respaldo sin AR.
- Modelo Core ML de segmentación de cielo empaquetado (p. ej. U²-Net small MIT, ~2.5 MB).
- Backend real para IA (créditos, App Store Server API, App Attest) y elección de proveedor tras benchmark.
- Luna (posición, fase), Vía Láctea, widgets, alertas de golden hour, exportar a PDF/hoja de rodaje.
- Overlay de encuadre por sensor/óptica (focal equivalente) y vídeo (aplicar la cadena con `AVVideoComposition`).
