# APP 3 – Visor de director barato

Informe de viabilidad · 1 de diciembre de 2026

> **En una frase:** técnicamente es viable con iPhone y AVFoundation, con una precisión del ±2-3 % tras calibrar. El límite físico está en la ultra gran angular del iPhone: unos 106° horizontales, que equivalen a unos 13,6 mm en full frame. El mercado, en cambio, está bien servido: Cadrage cuesta 19,99 € y tiene 4,8★. Solo hay hueco si el producto es **más fiable y más barato** que Artemis y está a la altura de Cadrage en calidad de datos.

---

## 1. Viabilidad técnica

### 1.1 Matemática del campo de visión

Para una lente rectilínea enfocada a infinito, el ángulo de visión (AOV) en cada eje es:

```
AOV_eje = 2 · atan( d_eje / (2 · f) )        d = ancho, alto o diagonal del ÁREA DE SENSOR USADA
```

| Concepto | Fórmula / regla | Ejemplo verificado (`tools/validate_lensmath.py`) |
|---|---|---|
| FOV horizontal | `2·atan(w / 2f)` | 50 mm en FF 36×24 → **39,60°** H; 26,99° V; 46,79° D |
| Super 35 | igual, con w = 24,89 mm (3-perf, referencia de Sony) | 35 mm → **39,15°** H |
| Crop factor | `43,27 / diagonal` (convención fotográfica) | S35 24,89×14 → 1,515; M4/3 → 2,0; APS-C 23,5×15,6 → 1,534 |
| Focal equivalente | `f · crop` (diagonal). En el visor se usa la **horizontal**: `f · 36 / (w · squeeze)` | Sirui 35 mm 1,33x en APS-C → 40,3 mm eq. H |
| Modo de grabación | Cada modo usa un **área distinta** del sensor: Open Gate, 16:9, S35 crop, 2.4:1… La BD guarda el ancho×alto real de cada modo | FX3 a 4K FF (35,6 mm) frente a S35 1,5x (≈23,7 mm): la misma óptica cierra 1,5x |
| Anamórfico | El squeeze `s` multiplica el ancho efectivo: `AOV_H = 2·atan(w·s / 2f)`; aspecto desanamorfizado = `w·s / h` | MA 50 mm 2x en 2.8K 4:3 (23,76×17,82) → 50,83° H, 2,667:1 |
| Aspect de entrega | Máscara centrada dentro del área desanamorfizada: letterbox si `entrega > captura`, pillarbox si no | 2.39 dentro de 16:9 → 74,4 % de alto; 9:16 dentro de 16:9 → 31,6 % de ancho |

Para pasar a la pantalla del iPhone, `LensMath.solve` calcula el zoom que hace que el encuadre objetivo quepa **entero** y ocupe el máximo:

```
pH = tan(FOV_H_móvil / 2) ;  pV = pH / aspecto_formato_móvil (4:3 con el preset .photo)
zoom = min( pH / tan(FOV_H_obj / 2) , pV / tan(FOV_V_obj / 2) )   → AVCaptureDevice.videoZoomFactor
recuadro = (tan(FOV_H_obj/2)·zoom/pH , tan(FOV_V_obj/2)·zoom/pV)  → fracción del preview
```

Si `zoom < minAvailableVideoZoomFactor`, el encuadre es más ancho de lo que el móvil puede ver. En ese caso se marca *fuera de rango*: se dibuja el recuadro en rojo, más grande que la pantalla, y se avisa. Si el zoom supera `maxZoom`, el recuadro se dibuja más pequeño y también se avisa.

### 1.2 Cámaras del iPhone y AVFoundation

- **FOV real:** `AVCaptureDevice.Format.videoFieldOfView` da el FOV **horizontal en grados** del formato **activo** ([Apple](https://developer.apple.com/documentation/avfoundation/avcapturedevice/format.md), [WWDC21](https://developer.apple.com/fr/videos/play/wwdc2021/10047/?time=1)). El valor depende del formato: 4:3 a sensor completo frente a 16:9 recortado, binning, etc. Por eso el prototipo usa `sessionPreset = .photo` (4:3), que da el mayor campo vertical y el mismo encuadre en preview y en foto.
- **Dispositivo virtual** (`builtInTripleCamera` / `builtInDualWideCamera`): `videoZoomFactor = 1` corresponde a la ultra gran angular, y el sistema cambia solo de cámara física en `virtualDeviceSwitchOverVideoZoomFactors`, que en un 14 Pro vale p. ej. `[2, 6]` ([Apple](https://developer.apple.com/documentation/avfoundation/avcapturedevice/virtualdeviceswitchovervideozoomfactors.md), [Zenn](https://zenn.dev/naoya_maeda/articles/3009bf3c91483a)). Así basta con un único zoom relativo a la ultra GA, y el sistema escoge la lente de mayor calidad. Con poca luz puede mantener la gran angular con recorte digital en lugar del tele: el **encuadre sigue siendo correcto** y solo baja la calidad.
- **Elección explícita de lente física** (alternativa, implementada en `LensMath.chooseLens` y testeada): se elige la cámara con el FOV más estrecho que aún contenga el objetivo a zoom mínimo, con `zoom = tan(fovLente/2) / tan(fovObjetivo/2)`. Sirve para un modo "lente fija" o para iPhones sin dispositivo virtual.
- **Límites por modelo:** la ultra gran angular de 13 mm eq. anuncia "120°", pero eso es la **diagonal** (13 mm → 118° D). En formato 4:3 son **≈106° horizontales** ([TechRadar](https://www.techradar.com/phones/iphone/iphone-16-pro-cameras)). El tele 5x de 120 mm da ≈20° D (≈16° H). Focales mínimas simulables (cálculo del script):

| Formato de destino | Con ultra GA (≈106° H) | Sin ultra GA (gran angular ≈70° H; iPhone SE, modelos antiguos) |
|---|---|---|
| Full frame 36 mm | **13,6 mm** | 25,7 mm |
| ARRI LF 36,7 mm | 13,8 mm | — |
| RED VV 40,96 mm | 15,4 mm | — |
| Super 35 24,89 mm | 9,4 mm | 17,8 mm |
| Anamórfico 2x en S35 4:3 | 17,9 mm | — |
| Sirui 1,6x en FF | 21,7 mm | — |

  Una ARRI Signature 12 mm en LF (113° H) **no se puede simular**. Un adaptador gran angular externo (Moment y similares) amplía el rango, pero hay que calibrarlo y añadirlo como "lente del móvil" en la tabla. Queda fuera del MVP.
- **Estabilización:** la estabilización de vídeo *cinematic* y *low latency* recorta el FOV ([TN2409](https://developer.apple.com/library/ios/technotes/tn2409/_index.html), [AVCaptureVideoStabilizationMode](https://developer.apple.com/documentation/avfoundation/avcapturevideostabilizationmode.md)). En los foros se describen diferencias entre preview y asset con la estabilización activa ([foro 751499](https://developer.apple.com/forums/thread/751499)). Con el preset `.photo` no se aplica estabilización de vídeo. Si se añade grabación de vídeo, hay que desactivarla o corregir el FOV.
- **Intrínsecos:** `AVCaptureConnection.isCameraIntrinsicMatrixDeliveryEnabled` entrega la matriz K con cada frame, y `fx` en píxeles da `FOV_H = 2·atan(ancho_px / 2fx)`. `AVCapturePhoto.cameraCalibrationData` también da intrínsecos y distorsión. Sirve como **comprobación en tiempo de ejecución** del valor de `videoFieldOfView` y para la calibración del MVP.
- **Corrección de distorsión** de la ultra GA (`isGeometricDistortionCorrectionEnabled`): recorta ligeramente el campo. Mark II Artist's Viewfinder publica "ángulos medidos en laboratorio y perfiles de distorsión de la ultra GA para iPhone 17" ([App Store](https://apps.apple.com/us/app/-/id711280537)). Es una señal clara de que los valores de la API **no bastan** para un producto profesional, y la calibración por modelo forma parte del MVP.
- **Orientación (iOS 17):** `AVCaptureDevice.RotationCoordinator` da los ángulos de preview y de captura. Ya está integrado en el prototipo.

### 1.3 Precisión esperada

| Fuente de error | Magnitud típica | Mitigación |
|---|---|---|
| FOV del iPhone (valor de la API frente al real, corrección de distorsión, *focus breathing* del móvil) | 1-4 % | Tabla de calibración por modelo y lente (carta de ajuste), con contraste por intrínsecos |
| Focal nominal de la óptica de cine frente a la real; *breathing* | 1-5 % (más a foco cercano) | Mostrar "a infinito"; en el MVP, opción de distancia de enfoque: `f_ef = f·(1+m)` |
| Datos de sensor por modo | 0-3 % si el dato no es oficial | Campo `verified`; fuente en cada registro; curación |
| Redondeo de zoom o recorte | <0,5 % | — |

Sin calibrar se espera un error de **±3-5 %** en el ángulo horizontal y, tras calibrar, de **±2-3 %**. Eso basta para decidir entre un 32 y un 40 mm, que es el uso real de un visor de director. No sustituye a un monitor en el set.

### 1.4 Bloqueantes

- **No hay bloqueantes duros.** Todas las APIs necesarias son públicas y estables desde iOS 13-17.
- **Bloqueantes blandos:**
  - Focales más anchas que la ultra GA: es imposible físicamente, y se resuelve con un aviso y el recuadro rojo.
  - iPhones sin ultra GA: el límite sube a unos 26 mm FF.
  - **Curación de la base de datos**, que es el verdadero foso de la competencia: Cadrage anuncia "miles de cámaras y ópticas".
  - Calibración de cada iPhone nuevo cada septiembre.

### 1.5 Fiabilidad de guardado (el gran fallo de Artemis)

Las reseñas de Artemis Pro describen fotos de scouting **borradas tras una actualización nocturna** (enero de 2024), fotos "borradas o *offline*" (mayo de 2024) y fotos que desaparecen de la biblioteca (noviembre de 2024) ([worldsapps](https://worldsapps.com/reviews-artemis-pro), [App Store](https://apps.apple.com/us/app/artemis-directors-viewfinder/id1164523253?see-all=reviews&platform=ipad)). Además, desde la v7 exige acceso **completo** a Fotos ([App Store ES](https://apps.apple.com/es/app/artemis-pro/id1164523253?l=en)).

Una hipótesis no verificada es que dependa de la fototeca o de iCloud Fotos como almacenamiento principal. Nuestro diseño, ya implementado en `ShotStore`, es este:

1. **Fuente de verdad propia:** `Application Support/Shots/<uuid>/`. Esta carpeta no la purga el sistema, entra en la copia de iCloud/Finder y no depende de permisos de Fotos.
2. **Orden de escritura con registro previo:** primero se escribe `original.jpg` (bytes de `AVCapturePhotoOutput`, sin procesar) y luego `shot.json`. Los dos se escriben con `Data.write(options: .atomic)` (fichero temporal y luego *rename*) y protección `completeUntilFirstUserAuthentication`. **Solo entonces** muestra la UI "Guardado". Después se genera `framed.jpg` (derivado) y se reescribe `shot.json`.
3. **Recuperación:** al arrancar, cualquier carpeta con `original.jpg` y sin `shot.json` se recupera como plano marcado "Recuperado". **Nunca se borra nada automáticamente.** El borrado del usuario mueve el plano a `ShotsTrash/`.
4. **Copia en Fotos opcional**, con permiso *solo añadir* (`PHAccessLevel.addOnly`). Nunca es la copia principal.
5. **MVP:** sincronización con iCloud mediante **CloudKit (`CKSyncEngine`, iOS 17)**: un `CKRecord` por plano y un `CKAsset` para la imagen, con los ficheros locales como fuente de verdad. La alternativa SwiftData + CloudKit con `@Attribute(.externalStorage)` es más rápida de escribir, pero exige que todos los campos sean opcionales, no admite restricciones `unique` y depura peor. Además se exporta un ZIP del proyecto (imágenes + JSON + CSV) como copia manual.
6. **Tests de migración:** `schemaVersion` en cada `shot.json` y tests que abren datos de versiones anteriores, para que nunca vuelva a pasar lo de la "actualización nocturna".

---

## 2. Competencia y precio objetivo

> No se ha podido abrir apps.apple.com ni cined.com directamente desde este entorno, porque la red no lo permite. Precios y valoraciones proceden de resultados de búsqueda que citan las fichas. **Hay que revisarlos en la App Store española antes de decidir.**

| App | Modelo y precio | Valoración / señales | Puntos fuertes | Críticas de usuarios |
|---|---|---|---|---|
| **Artemis Pro / Director's Viewfinder** (Chemical Wedding) | Pago único: **34,99 €** en ES, 29,99 $ en EE. UU. | ≈3,6/5 en las últimas 84 reseñas (instantánea de worldsapps); muy desigual según país | "Estándar de la industria"; *virtual stand-ins*; *looks*; Helios (sol); vídeo con títulos; Artemis Pro presentado en Cine Gear 2026 | **Pérdida de fotos** tras actualizaciones; exige acceso total a Fotos; *crashes*; usuarios que pagaron otra vez por "Pro", que era "exactamente lo mismo" |
| **Artemis Prime** | App de iPad de 99,99 $ (resultado de búsqueda); visor híbrido óptico/digital de hardware, históricamente unos 9.500 $ | Producto de alquiler (Keslow) | Hardware óptico real | Precio |
| **Cadrage Director's Viewfinder** | Pago único: **19,99 € / 19,99 $**, con En Familia | **4,8★ (341 valoraciones, EE. UU.)** | Miles de cámaras y ópticas, frame lines personalizadas, proyectos y escenas, PDF shot list, LUT/look, seguimiento del sol (v6.0, actualización gratis) | Pocas críticas públicas encontradas. La misma empresa empuja Cadrage Studio por suscripción (19,99 $/mes o 99,99 $/año) |
| **Mark II Artist's Viewfinder** | Pago único: **39,99 $** (¥5.000 en Japón) | Veterana desde 2013 | Ángulos medidos en laboratorio por iPhone (incluida la serie 17); perfiles de distorsión | Precio; orientada a foto y scouting |
| **Lenset** (Eyvin Studios) | Pago único: **11,99 $**, iOS 17 | Sin reseñas suficientes (nueva) | 63 cámaras de cine, equivalente 35 mm, LUT .cube, exportación de shot list, sin nube ni cuenta | Nueva y sin tracción |
| **FrameScope Viewfinder** | 9,99 $ | Nueva | Visor de cine | — |
| **FrameUp – Cinema Viewfinder** | Gratis + compra integrada (quita la marca) | — | *Freemium* | — |
| **Magic ViewFinder** (Film, Cinema, Sonic, Canonic, Nikon, Lumixus; R. Medvid) | Gratis con anuncios; **1,49 $/mes o 4,99 $ de pago único** | — | Una app por marca; LUTs; adaptadores | Anuncios; fragmentación |
| **Shot Designer** (Hollywood Camera Work) | Gratis + **Pro 22,99 € / 24,99 $** | — | Planta de cámaras y *blocking*, shot list, PDF/Excel | Guardar requiere Pro; cobros repetidos. **No es un visor** |
| **ShotDeck** | Suscripción **12,95 $/mes o 99,95 $/año** | — | Biblioteca de fotogramas de referencia | Precio. **No es un visor** (complementario) |
| *"Viewfinder Basic / Cine"* | No se encontró ninguna app con ese nombre en las búsquedas | — | — | — |

**Lectura del mercado:**

- El nicho existe y paga, con precios de 10 a 40 € en pago único. Hay un líder de calidad, **Cadrage** (4,8★, 19,99 €), y un líder de marca con problemas de confianza, **Artemis** (34,99 €).
- Entran apps baratas (Lenset a 11,99 $, FrameScope a 9,99 $), lo que presiona el precio a la baja.
- La diferenciación posible es:
  - fiabilidad demostrable ("nunca pierde un plano");
  - exportación de primera (PDF storyboard con plantillas, CSV, ZIP, compatibilidad con StudioBinder y Excel);
  - sincronización iPhone ↔ iPad;
  - precio.

**Precio objetivo:** *freemium* con desbloqueo **Pro de pago único a 14,99 €**, por debajo de Cadrage y muy por debajo de Artemis. Se puede lanzar a 9,99 € las dos primeras semanas.

- **Gratis:** formatos genéricos (FF, S35, M4/3, APS-C), focal libre, máscaras de entrega y hasta 30 planos; la exportación lleva marca de agua.
- **Pro:** base de datos completa, proyectos ilimitados, exportación sin marca, iCloud, ZIP y CSV.

Una suscripción no se justifica, porque CloudKit no tiene coste por usuario para el desarrollador y el mercado rechaza las suscripciones en herramientas de este tipo.

---

## 3. Alcance del MVP

1. **Visor calibrado:** dispositivo virtual con zoom continuo, tabla de calibración por modelo (iPhone 12-17, medida con carta), comprobación por intrínsecos, apaisado y vertical, aviso de fuera de rango o viñeteo.
2. **Base de datos curada y ampliable:** unas 150 cámaras y sus modos, y unos 60 sets de ópticas (esféricas y anamórficas). Búsqueda, favoritos, "mi kit" y **cámara u óptica personalizada** (introducir mm y squeeze). Actualizable por JSON remoto, sin publicar una nueva versión.
3. **Frame lines profesionales:** sensor, aspect de entrega (presets y personalizado), zona segura de acción y títulos, centro y tercios. Comparación A/B de dos focales.
4. **Captura robusta:** foto y metadatos (cámara, modo, sensor, óptica, focal, squeeze, aspect, FOV, GPS, rumbo, hora, proyecto, escena, plano, toma y notas). Guardado atómico previo a la confirmación, recuperación de huérfanos y papelera.
5. **Proyectos y shot list:** ordenar, renumerar, editar, filtrar por escena o localización.
6. **Exportación:** PDF storyboard (2 o 3 plantillas), CSV (separador configurable `,`/`;` para el Excel español), ZIP (imágenes + JSON + CSV), compartir con `ShareLink`. FDX se descarta en el MVP: Final Draft es un formato de guion y no de shot list. Se valorará más adelante una exportación compatible con StudioBinder.
7. **Sincronización iCloud** iPhone ↔ iPad (`CKSyncEngine`) y copia opcional a Fotos.
8. Localización es/en, accesibilidad básica, sin cuentas ni analítica invasiva.

*Fuera del MVP:* vídeo con títulos, LUT/looks, seguimiento del sol (lo tienen Cadrage y Artemis), *stand-ins* AR, adaptadores ópticos, Android y Mac.

---

## 4. Arquitectura Swift/SwiftUI nativa

```mermaid
flowchart LR
  subgraph UI[SwiftUI]
    VS[ViewfinderScreen] --> FL[FrameLinesOverlay]
    VS --> SS[SetupSheet]
    VS --> SL[ShotListView / ShotDetailView]
  end
  VM[ViewfinderModel<br/>@MainActor] --> LM[LensMath<br/>puro Foundation]
  VM --> DB[CameraDatabase<br/>database.json]
  VS --> VC[ViewfinderCamera<br/>AVCaptureSession + RotationCoordinator]
  VC -- PhoneLens FOV/aspect/zoom --> VM
  VS -- capturar --> VC
  VC -- Data JPEG --> ST[ShotStore<br/>ficheros atómicos]
  ST --> FR[FrameRenderer<br/>recorte + máscara]
  ST -. opcional .-> PH[PhotoLibrarySaver<br/>addOnly]
  ST -. MVP .-> CK[CloudSync<br/>CKSyncEngine]
  SL --> EX[Exporter<br/>PDF / CSV / ZIP]
  EX --> ST
  LOC[LocationProvider<br/>CoreLocation] --> VM
```

```
DirectorViewfinder/
├─ LensMath/        LensMath.swift          ← sin dependencias, 100 % testeado (XCTest + réplica Python)
├─ Database/        CameraDatabase.swift    ← Codable: CameraBody, RecordingMode, LensSet
├─ Resources/       database.json           ← datos con "verified" y "source" por registro
├─ Camera/          ViewfinderCamera.swift, CameraPreviewView.swift
├─ Store/           Shot.swift, ShotStore.swift, PhotoLibrarySaver.swift
├─ Export/          Exporter.swift (PDF/CSV), FrameRenderer.swift
├─ Location/        LocationProvider.swift
└─ UI/              ViewfinderModel, ViewfinderScreen, FrameLinesOverlay, SetupSheet, ShotListView
```

Decisiones:

- **LensMath** es puro y determinista. Toda la lógica de "qué zoom y qué recuadro" vive ahí, y se valida en Linux con Python y en Xcode con XCTest usando los mismos casos.
- **ViewfinderCamera** encapsula AVFoundation en una cola propia, publica un `PhoneLens` (FOV, aspecto y rango de zoom) y no sabe nada de cine.
- **ShotStore** usa ficheros como fuente de verdad. Para el MVP se añade un índice (SwiftData opcional) solo si hace falta para buscar en miles de planos.
- **Exporter** no depende de la UI y genera en `Task.detached`.

---

## 5. Prototipo

**Ubicación:** `Prototipo/` (ver `Prototipo/README.md`).

**Cómo abrirlo:**

```bash
cd apps/03-director-viewfinder/Prototipo && brew install xcodegen && xcodegen generate && open *.xcodeproj
```

Después hay que elegir el equipo de firma y ejecutar en un iPhone con iOS 17 o posterior. Los tests se lanzan con ⌘U.

**Qué hace:**

- Visor apaisado con `AVCaptureSession` (dispositivo virtual triple, dual o simple, preset `.photo`) y preview `.resizeAspect`.
- Pickers de cámara (agrupadas por marca), modo, set de ópticas o zoom, focal (lista o *slider*) y aspect de entrega.
- Claqueta (proyecto, escena, plano, toma, notas) con toma autoincremental.
- Cálculo en vivo del FOV H/V/D, el crop, la focal equivalente y el zoom del móvil. El zoom se aplica de forma automática.
- Frame lines: recuadro del sensor en amarillo (rojo si está fuera de rango) y máscara de entrega. Avisos de viñeteo y de datos no verificados.
- **Captura con guardado robusto:** original y `shot.json` atómicos **antes** de confirmar, luego imagen encuadrada (recorte + máscara burned-in) y copia opcional a Fotos. Se recuperan las capturas huérfanas.
- Lista de planos con miniaturas, edición de claqueta y notas, borrado a papelera, y **exportación PDF storyboard** (A4 apaisado, 6 viñetas por página, `UIGraphicsPDFRenderer`) y **CSV** (RFC 4180, UTF-8 con BOM) mediante `ShareLink`.
- **Tests XCTest:** `LensMathTests` (14 casos: FOV conocidos, crop, anamórfico, encaje en el móvil, selección de lente, fuera de rango, máscaras, viñeteo) y `StoreAndDatabaseTests` (carga y coherencia de la BD, persistencia tras relanzar, recuperación de huérfanos, escape CSV).

**Validaciones ejecutadas en este entorno**, donde no hay Xcode ni compilador Swift:

- `python3 tools/validate_lensmath.py` → **todas las comprobaciones pasan** (29 casos, los mismos valores que XCTest). Imprime además la tabla de focales mínimas simulables.
- `python3 tools/validate_database.py` → **BD válida y coherente**: 27 cámaras reales y una entrada de formatos genéricos, 79 modos (15 verificados con fuente oficial) y 20 ópticas o sets (12 sets de fijos con 109 focales y 8 zooms, 7 anamórficos). Se comprueba que el área del modo sea ≤ que el sensor, que el aspecto en mm coincida con el aspecto en píxeles (±3 %), que el pitch esté entre 2 y 9 µm, que las focales estén ordenadas, que el squeeze sea estándar y que el círculo de imagen sea plausible.
- **El código Swift se ha revisado a mano y no se ha compilado nunca.** Pueden aparecer *warnings* de concurrencia o pequeños errores de tipos en la primera compilación con Xcode.

**Qué falta respecto al MVP:**

- Calibración por modelo de iPhone (ahora se fía de `videoFieldOfView` del dispositivo virtual; hay que verificar en dispositivo que corresponde a la ultra GA).
- Modo vertical.
- Selección manual de lente física.
- Proyectos múltiples y reordenación.
- iCloud.
- ZIP.
- Separador CSV configurable.
- Plantillas de PDF.
- Cámara u óptica personalizada.
- Búsqueda en la BD.
- Completar y verificar los datos marcados `"verified": false` (64 de 79 modos).
- Iconos, localización y accesibilidad.

---

## 6. Estimación de esfuerzo del MVP y riesgos

**Supuesto:** un desarrollador iOS sénior a tiempo completo. Los datos los cura una persona del ámbito de la cinematografía a tiempo parcial, en paralelo.

| Bloque | Semanas |
|---|---|
| Cámara: dispositivo virtual, vertical/apaisado, lente fija opcional, comprobación por intrínsecos | 1,5 |
| Calibración: protocolo con carta, medición en 6-8 iPhones, tabla JSON, test de regresión | 1,5 |
| LensMath ampliado (distancia de foco, personalizado) + BD: búsqueda, favoritos, kit, JSON remoto | 1,5 |
| Captura, persistencia, proyectos, papelera, migraciones | 1,5 |
| Exportación: PDF con plantillas, CSV configurable, ZIP | 1,0 |
| Sincronización iCloud (`CKSyncEngine`) y resolución de conflictos | 2,0 |
| UI/UX, onboarding, accesibilidad, es/en, compra integrada (StoreKit 2) | 2,0 |
| QA en dispositivos, TestFlight con DoP/directores, envío a App Store | 1,5 |
| **Total** | **≈12,5 semanas (unos 3 meses)**; sin iCloud, unas 10,5 |

**Riesgos principales:**

1. **Mercado** (el principal): Cadrage ya resuelve bien el problema (4,8★, 19,99 €) y hay apps nuevas a 10-12 $. El público es reducido: DoP, directores, alumnos de cine y fotógrafos de localizaciones. El techo de ingresos es bajo, del orden de miles de euros al año, salvo que haya una diferenciación clara o una distribución propia (escuelas de cine, *rental houses*).
2. **Precisión y calibración:** cada iPhone nuevo exige medir. Un error visible del 5 % destruye la credibilidad entre profesionales.
3. **Datos:** mantener cientos de cámaras y modos correctos es un trabajo continuo. Ahora mismo el 81 % de los modos de la BD están marcados sin verificar.
4. **Plataforma:** cambios de Apple en el pipeline de cámara (cambio de lente, recortes, distorsión) y en iCloud.
5. **Confianza:** el argumento "no pierde fotos" hay que demostrarlo con tests de migración y un historial limpio. Un solo bug de pérdida anula la propuesta.

**Notas:**

- Viabilidad técnica: **8/10**. Todo es posible con APIs públicas. La única limitación física, el ancho máximo, está acotada y se puede comunicar al usuario.
- Oportunidad de mercado: **4/10**. El nicho está saturado, con un buen incumbente y precios a la baja. Solo hay hueco para una propuesta "fiable, barata y bien exportada", o como pieza dentro de una suite de producción más amplia.

---

## 7. Fuentes

**APIs y técnica**

- Apple – AVCaptureDevice.Format (`videoFieldOfView`, FOV horizontal en grados): https://developer.apple.com/documentation/avfoundation/avcapturedevice/format.md
- Apple – virtualDeviceSwitchOverVideoZoomFactors: https://developer.apple.com/documentation/avfoundation/avcapturedevice/virtualdeviceswitchovervideozoomfactors.md
- Zenn – zoom del triple camera (1.0 = ultra GA, switch-over [2, 6] en 14 Pro): https://zenn.dev/naoya_maeda/articles/3009bf3c91483a
- Apple – AVCaptureVideoStabilizationMode: https://developer.apple.com/documentation/avfoundation/avcapturevideostabilizationmode.md
- Apple – Technical Note TN2409 (la estabilización cinematográfica reduce el FOV): https://developer.apple.com/library/ios/technotes/tn2409/_index.html
- Apple Developer Forums – FOV con estabilización en iPhone 15 Pro Max: https://developer.apple.com/forums/thread/751499
- Apple Developer Forums – FOV de cámara en fotos: https://developer.apple.com/forums/thread/97353
- WWDC21 sesión 10047 (uso de `activeFormat.videoFieldOfView`): https://developer.apple.com/fr/videos/play/wwdc2021/10047/?time=1
- TechRadar – cámaras del iPhone 16 Pro (13 mm / 120°, 24 mm, 120 mm 5x): https://www.techradar.com/phones/iphone/iphone-16-pro-cameras

**Competencia**

- Artemis Pro (App Store ES/US/GB): https://apps.apple.com/es/app/artemis-pro/id1164523253?l=en · https://apps.apple.com/us/app/-/id1164523253 · https://apps.apple.com/gb/app/artemis-pro/id1164523253
- Reseñas de Artemis (pérdida de fotos): https://worldsapps.com/reviews-artemis-pro · https://apps.apple.com/us/app/artemis-directors-viewfinder/id1164523253?see-all=reviews&platform=ipad · https://filmlifestyle.com/artemis-pro-review/
- Artemis Pro en Cine Gear 2026 (Newsshooter): https://www.newsshooter.com/2026/06/10/artemis-pro-directors-viewfinder/
- Artemis Prime: https://www.chemicalwedding.tv/artemis-prime · https://apps.apple.com/us/app/-/id1127558565 · https://www.emmys.com/node/490596 · https://www.keslowcamera.com/gear/artemis-prime-directors-viewfinder-digital/
- Artemis y Cadrage añaden seguimiento solar (CineD): https://www.cined.com/artemis-and-cadrage-add-sun-tracking-directors-viewfinder-apps-converge-on-sun-position-pre-vis/
- Cadrage Director's Viewfinder: https://apps.apple.com/us/app/id793232740 · https://alternativeto.net/software/cadrage-director-s-viewfinder/about
- Cadrage Studio (suscripción): https://www.cined.com/cadrage-studio-officially-released-pre-production-suite-exits-early-access-with-subscription-pricing/
- Mark II Artist's Viewfinder: https://apps.apple.com/us/app/-/id711280537
- Lenset: https://apps.apple.com/us/app/id6761785149 · FrameScope: https://apps.apple.com/app/id6760400333 · FrameUp: https://apps.apple.com/us/app/-/id6504837642
- Magic ViewFinder (familia): https://apps.apple.com/app/id1481962177 · https://apps.apple.com/us/app/id1347694867?l=en-us
- Shot Designer: https://apps.apple.com/us/app/shot-designer/id556342711 · https://apps.apple.com/ca/app/shot-designer/id556342711
- ShotDeck, precios: https://help.shotdeck.com/plans/subscription-pricing
- Recopilatorio de apps de cinematografía 2026: https://www.danielgrindrod.com/blog/apps2025

**Sensores y modos (base de datos)**

- ARRI ALEXA 35, póster de formatos (4.6K OG 27,99×19,22 mm): https://www.arri.com/resource/blob/296424/88454a5a3dee9fe1d3fd68e75aa3411e/alexa-35-recording-format-poster-data.pdf
- ARRI ALEXA Mini LF, ficha técnica (36,70×25,54; 35,64×20,05; 31,68×17,82): https://www.arri.com/resource/blob/261224/0654da7b1dda042b23b1b6c254c1f8c3/alexa-mini-lf-flyer-technical-data-sheet-data.pdf
- ARRI ALEXA Mini, áreas de grabación (3.4K OG 28,25×18,17): https://www.arri.com/resource/blob/178064/d84031615b6bf09446aeb7972066b129/alexa-mini-recording-areas-surround-views-and-framelines-sup-4-0-data.pdf
- RED V-RAPTOR 8K VV (40,96×21,60): https://docs.red.com/955-0199/955-0199_V1.2_Rev_A_RED_PS_V-RAPTOR_Operation_Guide/Content/C_TechSpecs/Specs_V-RAPTOR.htm
- RED KOMODO 6K (27,03×14,26): https://docs.red.com/955-0190_v1.3/955-0190_v1.3_REV-1.3_RED_PS_KOMODO_Operation_Guide/Content/A_TechSpecs/Specs_KOMODO_6K.htm
- Sony VENICE 2 (8.6K 8640×5760, modos): https://pro.sony/en_AU/products/digital-cinema-cameras/venice2
- Sony Super 35 = 24,89×14 mm (3-perf): https://pro.sony/ue_US/technology/full-frame-sensor
- Sony FX3 (modo S35 solo HD): https://www.newsshooter.com/2021/02/24/sony-fx3-announced/ · FX6: https://www.newsshooter.com/2021/03/11/sony-fx6-review/ · FX30: https://www.dpreview.com/reviews/sony-fx30-initial-review · A7S III: https://www.bhphotovideo.com/explora/video/features/the-a7s-iii-compared
- Canon EOS C70 (4K S35 26,2×13,8): https://nofilmschool.com/canon-eos-c70
- Blackmagic Pocket 6K (23,10×12,99): https://www.engadget.com/2019-08-26-blackmagic-bmpcc-6k-review-peerless-video-power.html
- Blackmagic URSA Mini Pro 12K (27,03×14,25; 12288×6480): https://www.blackmagicdesign.com/products/blackmagicursaminipro/techspecs/W-URSA-34
- Blackmagic Cinema Camera 6K (36×24, 6048×4032 OG): https://www.blackmagicdesign.com/products/blackmagiccinemacamera/techspecs/W-CIN-17
- URSA Cine 12K LF (35,64×23,32): https://cameradecision.com/compare/Canon-EOS-C70-vs-Blackmagic-URSA-Cine-12K-LF-Body
- Panasonic GH7 (17,3×13,0): https://apotelyt.com/camera-specs/panasonic-gh7-sensor-size
- Nikon ZR (35,9×23,9; 6K R3D NE): https://www.dpreview.com/reviews/0337761917/3 · https://www.nikon.com/company/news/2025/0910_imaging_01/
- DJI Ronin 4D (FF 36×24): https://www.dji.com/ronin-4d/specs

**Ópticas**

- ZEISS CP.3 (10 focales 15-135): https://www.zeiss.com/cine/cp3
- ARRI Signature Prime (16 focales 12-280): https://www.arrirental.com/resource/blob/225644/19851d0ec1bdff88d86e254dd71f34f3/signature-brochure-data.pdf
- Cooke S4/i (18 ópticas 12-300): https://cookeoptics.com/?p=2648 · https://www.keslowcamera.com/gear/cooke-s4-and-s4i-primes/
- Sigma Cine FF High Speed (CI 43,3 mm): https://www.sigma-global.com/en/cine-lenses/ff-high-speed-prime/50_15/
- DZOFilm Vespid (CI 45,5 mm): https://www.cined.com/jp/?p=162007
- ARRI/ZEISS Master Anamorphic (28-180, 2x): https://arri.com/en/cine-lenses/arri-zeiss-fujinon-lenses/master-anamorphics/arri-master-anamorphic-technical-data
- Sirui Venus 1,6x FF: https://store.sirui.com/products/sirui-venus-anamorphic-lens-kit · https://www.35mmc.com/31/07/2023/news-sirui-adds-150mm-focal-length-to-1-6x-t2-9-venus-anamorphic-lens-series/
- Sirui 1,33x APS-C (24/35/50/75): https://nofilmschool.com/sirui-launches-75mm-133x-anamorphic-lens · https://nofilmschool.com/sirui-ships-new-24mm-aps-c-anamorphic-lens
