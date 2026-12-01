# Prototipo – Visor de director (iOS 17+, SwiftUI)

Visor que simula el encuadre de una cámara de cine (sensor + modo de grabación) con un objetivo
concreto (focal + squeeze anamórfico), dibuja el aspect ratio de entrega y guarda cada plano con
metadatos en una shot list exportable a PDF (storyboard) y CSV.

## Requisitos

- macOS con Xcode 15 o posterior (Swift 5.9+, SDK iOS 17).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen).
- Un iPhone físico con iOS 17+ (el simulador no tiene cámara: la app arranca pero sin preview).

## Generar y abrir el proyecto

```bash
cd apps/03-director-viewfinder/Prototipo
brew install xcodegen          # solo la primera vez
xcodegen generate              # crea DirectorViewfinder.xcodeproj a partir de project.yml
open DirectorViewfinder.xcodeproj
```

1. En el target *DirectorViewfinder* → *Signing & Capabilities*, elige tu equipo
   (o rellena `DEVELOPMENT_TEAM` en `project.yml` y vuelve a ejecutar `xcodegen generate`).
2. Ejecuta en el iPhone (⌘R). La app solo funciona en apaisado.
3. Tests: ⌘U (target *DirectorViewfinderTests*: `LensMathTests`, `StoreAndDatabaseTests`).

## Validación sin Xcode (Linux/CI)

```bash
python3 tools/validate_lensmath.py    # réplica 1:1 de LensMath.swift con los mismos casos que XCTest
python3 tools/validate_database.py    # JSON válido + coherencia física de cámaras y ópticas
```

## Estructura

| Ruta | Contenido |
|---|---|
| `DirectorViewfinder/LensMath/LensMath.swift` | Matemática pura: FOV H/V/D, crop factor, focal equivalente, squeeze, encaje en el móvil (zoom + recuadro), máscara de entrega, viñeteo |
| `DirectorViewfinder/Database/CameraDatabase.swift` + `Resources/database.json` | 27 cámaras (79 modos) + formatos genéricos, 20 ópticas/sets |
| `DirectorViewfinder/Camera/` | `ViewfinderCamera` (AVCaptureSession, dispositivo virtual, zoom, captura, `RotationCoordinator`) y preview |
| `DirectorViewfinder/Store/` | `Shot` (metadatos) y `ShotStore` (un directorio por plano, escritura atómica, recuperación de huérfanos), copia opcional a Fotos |
| `DirectorViewfinder/Export/` | `FrameRenderer` (recorte + máscara) y `Exporter` (CSV RFC 4180 y PDF A4 con `UIGraphicsPDFRenderer`) |
| `DirectorViewfinder/UI/` | Pantalla de visor, configuración, lista de planos y detalle |
| `tools/` | Scripts Python de validación |

## Qué hace

- Elige cámara → modo de grabación (área real de sensor en mm) → set de ópticas/zoom → focal → aspect de entrega.
- Calcula FOV horizontal/vertical/diagonal y aplica `videoZoomFactor` para que el encuadre simulado
  ocupe el máximo del preview; dibuja el recuadro del sensor (amarillo, rojo si es más ancho de lo que el
  móvil puede ver) y la máscara de entrega (2.39, 1.85, 16:9, 4:3, 9:16…).
- Botón de captura: guarda **primero** la foto original y el `shot.json` de forma atómica y solo
  entonces muestra "Guardado"; después genera la imagen encuadrada y, si se activa, copia a Fotos.
- Lista de planos con edición de claqueta/notas, borrado a papelera interna y exportación PDF/CSV con `ShareLink`.

## Qué falta (ver INFORME.md §5)

Calibración por modelo de iPhone, selección manual de cámara física, iCloud/CloudKit, proyectos múltiples,
FDX/ZIP, vídeo, LUTs, iPad, accesibilidad y localización completa.
