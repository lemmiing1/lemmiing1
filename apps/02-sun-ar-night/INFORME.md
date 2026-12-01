# App 2: Sol en AR + simulación nocturna (day-for-night)

**Idea:** apuntas con el iPhone y ves en realidad aumentada la trayectoria del sol, el ocaso y la golden/blue hour.
**Diferencial:** con un toque, ver ese mismo plano «de noche» (simulación day-for-night), para preproducción
y scouting.

**Veredicto rápido**
- **Viabilidad técnica: 7,5/10.** Sol + AR es tecnología probada. La noche «clásica» en el dispositivo es fácil. La noche generativa fiel es posible vía API, aunque irregular.
- **Oportunidad de mercado: 5/10.** El sol en AR está ya muy comoditizado: en 2026 Cadrage, Artemis y Lightframer lo han integrado en sus visores. La simulación nocturna es la única novedad real, y es fácil de copiar.

---

## 1. Viabilidad técnica

### 1.1 Qué es posible (y cómo)

| Pieza | Enfoque | Estado |
|---|---|---|
| Cálculo solar | Ecuaciones NOAA (Meeus) en Swift puro, sin dependencias | **Hecho y validado** (ver §5): error < 0,02° frente a NREL SPA |
| Orientación AR | `ARWorldTrackingConfiguration.worldAlignment = .gravityAndHeading` (+Y arriba, −Z norte, +X este) | Implementado en el prototipo |
| Fallback sin AR | CoreMotion `CMAttitudeReferenceFrame.xTrueNorthZVertical` + `CLHeading.trueHeading` | Diseñado (vista brújula 2D) |
| Corrección de brújula | «Calibrar con el sol»: centrar el sol real en la retícula; Δ = azimut cámara − azimut calculado | Implementado |
| Render AR | Prototipo: SceneKit (`ARSCNView`). MVP: overlay 2D proyectado (`ARCamera.projectPoint`) o RealityKit | Ver §4 |
| Noche on-device | Cadena Core Image + máscara de cielo Core ML + profundidad LiDAR | Implementado (sin modelo de cielo) |
| Noche generativa | API en la nube (FLUX.1 Kontext / Gemini Flash Image / OpenAI Images) a través de un backend propio | Stub documentado |

**Cálculo solar.** NREL SPA (Reda & Andreas) es la referencia (±0,0003°, años −2000 a 6000). Para cine sobra
el algoritmo NOAA: su error es de ~0,01–0,02°, unas 30 veces menor que el diámetro aparente del sol (~0,53°).
Las convenciones usadas son estas:
- Amanecer y ocaso a −0,833° (refracción 34′ + semidiámetro 16′).
- Golden hour en [−4°, +6°].
- Blue hour en [−6°, −4°].
- Crepúsculo civil a −6°, náutico a −12° y astronómico a −18°.

La golden y la blue hour no tienen definición oficial. timeanddate usa ±6° para la golden y −4° a −8° para la
blue, así que los umbrales son configurables (`SolarThresholds`). La NOAA declara una precisión de unos ±1 min
para orto y ocaso entre ±72° de latitud, limitada sobre todo por la variabilidad de la refracción.

**Librerías existentes.**
- `ceeK/Solar` (MIT): solo calcula orto y ocaso.
- `Sunlitt/SunKit`: es de un competidor (Sunlitt) y depende de CoreLocation. Habría que revisar su licencia.
- `Timac/SunCalc`: port de SunCalc JS, con sol y luna.

Recomendación: **implementación propia** (≈250 líneas, ya hecha y validada). Para la Luna en el MVP se puede
portar SunCalc o Meeus cap. 47 (≈1 semana con tests).

### 1.2 Precisión realista en AR

La precisión **no la limita la astronomía sino la brújula**:

- **Inclinación (gravedad):** ARKit/VIO es muy estable. Error de elevación esperado < 1°.
- **Rumbo (azimut):** `.gravityAndHeading` usa el magnetómetro. ARKit no publica la precisión del rumbo, así que conviene leer `CLHeading.headingAccuracy`. Ese valor mide la desviación frente al norte *geomagnético*. Hay desarrolladores que solo arrancan la sesión si es ≤ 20°.
- **Problemas reportados en foros de Apple:**
  - El rumbo deriva tras dar vueltas y hay que reiniciar la sesión.
  - Aparece el error `sensorFailed` (102) cuando la brújula no encuentra el norte magnético. La solución habitual es caer a `.gravity`.
  - Hay casos de `trueHeading` desviado unos 100° con interferencias (coches, estructuras metálicas, trípodes).

**Estimación honesta** (son estimaciones de ingeniería, no mediciones: hay que validarlas en campo durante el MVP):

| Escenario | Error de azimut esperado |
|---|---|
| Brújula calibrada, al aire libre, lejos de metal | ~3–10° |
| Entorno urbano, cerca de coches o estructuras | 10–30°, con casos peores |
| Tras «calibrar con el sol» (o con un punto de referencia del mapa) | **~1–2°** (limitado por apuntar a mano y por la deriva) |

**ARGeoTracking** (`ARGeoTrackingConfiguration`) solo funciona en ciudades concretas con imágenes de Apple Maps,
mayoritariamente de EE. UU. (más de 25 ciudades en 2021, más Londres y otras). Además exige comprobar la
disponibilidad en tiempo de ejecución. **No sirve como base para un producto de scouting global**; como mucho,
como mejora opcional donde esté disponible.

### 1.3 Simulación nocturna: comparación de opciones

| Opción | Calidad «noche fiel al plano» | Latencia | Coste marginal | Privacidad | Comentario |
|---|---|---|---|---|---|
| **a) Core Image clásico** (subexposición −2 EV, balance tungsteno, matriz Purkinje, desaturación, cielo oscurecido con máscara, caída por profundidad LiDAR, viñeta, grano, estrellas) | Media: «noche de luna» creíble, como un DFN de rodaje. No enciende luces | **< 100 ms** a 1600 px, tiempo real | **0 €** | Total | Es exactamente la técnica DFN real (−2 stops, azul, desaturar, oscurecer cielo). Base del MVP |
| a+) + segmentación de cielo Core ML | Mejora mucho cielos y estrellas | +20–50 ms (estimado) | 0 € | Total | Vision no trae segmentación de cielo y el DeepLabV3 de la galería de Apple no tiene clase «cielo». Existe un U²-Net-small de cielo con licencia MIT (~2,5 MB, 384×384). Falla con edificios claros y nubes texturadas |
| **b) Generativo on-device:** Core ML Stable Diffusion (apple/ml-stable-diffusion) | Media-baja para conservar la geometría. Necesita img2img + ControlNet (profundidad/bordes) | 512×512 en texto a imagen: **~31 s en iPhone 15 Pro Max** según Apple; terceros dicen 8–12 s. Con ControlNet, más | 0 € por imagen, pero modelo de **~1–2 GB** | Total | Calor, batería, descarga enorme y resolución baja. **No para el MVP**; quizá en v2 |
| b') Apple Image Playground / `ImageCreator` | **No apto**: solo estilos Animation, Illustration y Sketch, sin fotorrealismo | — | 0 € | — | Además `ImageCreator` está **deprecado** desde la WWDC26. Descartado |
| **c) API en la nube** (edición por instrucción) | **Alta en el mejor caso**: puede «encender» ventanas y farolas, generar cielo nocturno y reflejos. Pero hay alucinaciones y cambios de geometría ocasionales | ~3–20 s (según proveedor; sin benchmark propio) | **~0,03–0,05 $/imagen** | Imagen y posible localización salen del dispositivo: requiere consentimiento | Google advierte que en Gemini Flash Image los «grandes cambios de iluminación (como de día a noche)» pueden dar resultados poco naturales |

**Precios de API consultados (diciembre de 2026, por imagen de ~1 MP):**
- **FLUX.1 Kontext [pro]** (Black Forest Labs, directo o vía fal.ai): **0,04 $**.
- **Kontext [dev]** (proveedores de terceros): ~0,025 $.
- **Gemini 2.5 Flash Image («Nano Banana»):** **0,039 $** (1290 tokens de salida a 30 $/M). Lote: ~0,02 $. Google lo retira en marzo de 2027; su sucesor, Nano Banana 2 / Gemini 3.1 Flash Image, sale a ~0,034 $.
- **OpenAI gpt-image-1:** 0,011, 0,042 o 0,167 $ (calidad baja, media o alta, 1024²). Está retirado desde el 23 de octubre de 2026.
- **gpt-image-1.5:** ~0,009–0,133 $.
- **gpt-image-2:** se factura por tokens (8 $/M de entrada de imagen y 30 $/M de salida). En edición, la imagen de entrada encarece la operación entre 2 y 3 veces.

**Recomendación:**
1. **MVP con el filtro on-device** (gratis, instantáneo y en tiempo real sobre la cámara), con un modelo de cielo de pocos MB y profundidad LiDAR cuando exista.
2. **Botón «IA premium»** que envía el fotograma a un **backend propio**, nunca con claves en la app.
   - Proveedor por defecto: **FLUX.1 Kontext [pro]** (pensado para editar conservando el contexto), con Gemini Flash Image como alternativa. Hay que elegirlo tras un **benchmark propio de 50 planos**, midiendo fidelidad de geometría (SSIM/bordes), realismo y latencia.
   - Se cobra con **créditos**, incluidos en la suscripción Pro o en packs.
3. Mostrar siempre el antes/después y **«regenerar»**, que también consume crédito.

### 1.4 Bloqueantes claros

- **Ninguno técnico duro.** Todas las piezas existen y el algoritmo solar está validado.
- **Bloqueante de producto:** sin calibración, el error de la brújula (5–30°) hace que la trayectoria «no cuadre» con lo que se ve. Por eso la **calibración con el sol o con un punto de referencia es obligatoria en el MVP**. Para las sesiones nocturnas o nubladas hará falta calibrar con un punto del mapa (MapKit).
- **La IA no es determinista ni 100 % fiel a la geometría**, así que debe venderse como «previsualización», no como referencia exacta.
- Hay que **compilar y probar en un dispositivo** (el prototipo no se ha compilado; ver §5).

---

## 2. Competencia y precio objetivo

| App | Precio (EE. UU., salvo nota) | Modelo | Valoración | AR del sol | ¿Simula noche / DFN? |
|---|---|---|---|---|---|
| **Sun Seeker** (ozPDA) | 11,99 $ (hasta 14,99 $ según tienda) | Pago único | 4,8 ★ (~13 000, agregador) | Sí (vista 3D AR) | No |
| **Sun Surveyor** | 9,99 $ (Lite gratis) | Pago único | n/d | Sí (sol y luna, efemérides) | No |
| **Helios Pro** (Chemical Wedding) | 17,99 $ (19,99 € en la UE) | Pago único | n/d | Sí (Live View con calibración) | No |
| **PhotoPills** | 10,99 $ / **12,99 € en España** | Pago único, sin compras integradas | 4,7 ★ (~1500) | Sí (sol, luna y Vía Láctea en 3D AR) | No (planifica la noche astronómica, no simula DFN) |
| **Sunlitt** | Gratis + PRO 19,99 $/año, 3,99 $/mes o 39,99 $ de por vida (otra tienda: 9,99 $/año) | Freemium + suscripción | 4,7 ★ (~650) | Sí (las sombras en AR son PRO) | No |
| Sun Seeker – Track Sunlight (otro desarrollador, 2026) | Gratis + 19,99 $/año o 4,99 $/mes | Suscripción | n/d | Sí | No |
| Ephemeris | Gratis + 11,99 $ de por vida | Freemium | n/d | Sí | No |
| **Lightframer Pro** (2026) | 19,99 $ (22,99 €) | Pago único | n/d | Seguimiento del sol sobre el visor de cine | No |
| **Cadrage** 6.0 (2026) | Actualización gratuita para usuarios | Pago único (visor) | n/d | Trayectoria del sol en el visor | No |
| **Artemis Pro** 8.9 (2026) | Visor de pago | Pago único | n/d | Integra Helios Live-View | No |
| DOPro | 5,99 $ | Pago único | n/d | Seguimiento del sol | No |
| AI Sky Replace / Timelapse AI, Dark Studio | Gratis + compras / pago | Consumo | n/d | No | Día→noche de consumo (timelapse/foto), no para cine ni ligado al sol |

**Lectura del mercado.**
- La AR del sol es un *commodity*. Los visores de dirección que ya usan los profesionales la integraron en 2026, y en algún caso gratis.
- Nadie combina «trayectoria solar + previsualización nocturna del mismo plano + datos de rodaje». Ese es el hueco, pero es estrecho y lo puede ocupar Chemical Wedding o Cadrage con una actualización.
- Los profesionales están acostumbrados a pagar una vez entre 10 y 20 €.

**Precio objetivo (recomendado):**
- **Descarga gratuita** con funciones solares completas para el día actual y 3 renders de IA de prueba.
- **Pro (pago único) 14,99 €:** cualquier fecha y lugar, mapa, calibración, filtro de noche on-device completo, exportar.
- **Créditos de IA:** pack de 25 renders por 4,99 €, o **Pro+ por 3,99 €/mes / 29,99 €/año con 40 renders al mes**.

Así el coste variable queda siempre cubierto: 40 × 0,04 $ ≈ 1,6 $ frente a unos 2,8 € netos al mes tras la comisión
de Apple del 15–30 %.

---

## 3. Alcance del MVP

1. **Motor solar + Luna:** posición, orto y ocaso, golden y blue hour, crepúsculos, fase y posición lunar. Umbrales configurables y zona horaria del lugar.
2. **Vista AR de la trayectoria:** cualquier fecha y hora, deslizador temporal, marcas horarias, sol y luna. Indicador de precisión de la brújula y **calibración con el sol o con un punto de referencia**. Si no hay ARKit o falla la brújula, vista brújula 2D.
3. **Planificador en mapa** (MapKit): elegir localización remota, línea de azimut del sol en el mapa y horas clave.
4. **Simulación nocturna on-device** en directo sobre la cámara y en fotos:
   - presets «Luna», «Urbano sodio» y «Blue hour»;
   - máscara de cielo Core ML y profundidad LiDAR;
   - comparador antes/después.
5. **IA premium (nube):** render fotorrealista del fotograma con créditos, a través de un backend propio con StoreKit 2 y App Attest, con consentimiento explícito.
6. **Localizaciones** (SwiftData + CloudKit): coordenadas, encuadre (azimut y focal), notas, capturas día/noche. **Exportar PDF** con horas clave para la hoja de rodaje.
7. **Alertas** de golden y blue hour para una localización guardada (notificaciones locales).

Queda fuera del MVP:
- generativo on-device;
- vídeo día→noche;
- sombras en AR;
- Vía Láctea;
- colaboración multiusuario;
- Android.

---

## 4. Arquitectura Swift/SwiftUI nativa

```mermaid
flowchart LR
  subgraph Core["Módulos puros (Swift Package, testeables en macOS/Linux)"]
    SE[SolarEngine<br/>posición · eventos · trayectoria]
    ME[MoonEngine<br/>fase · posición]
  end
  subgraph Sensors["Sensores"]
    LOC[LocationProvider<br/>CoreLocation: GPS, heading, accuracy]
    MOT[MotionFallback<br/>CMAttitude xTrueNorthZVertical]
  end
  subgraph AR["ARSunPathView"]
    ARC[ARSunController<br/>ARSession .gravityAndHeading]
    CAL[Calibration<br/>sol / punto de referencia → headingOffset]
    REN[Renderer<br/>proto: SceneKit · MVP: overlay 2D proyectado o RealityKit]
  end
  subgraph Night["NightSimulator (protocolo)"]
    NS{{NightSimulator}}
    CI[CoreImageNightSimulator<br/>CIFilters + SkySegmenter Core ML + LiDAR]
    CL[CloudNightSimulator<br/>→ backend propio → FLUX Kontext / Gemini]
  end
  subgraph Data["Persistencia"]
    SD[(SwiftData ScoutSpot<br/>+ CloudKit)]
    ST[StoreKit 2: Pro + créditos]
  end
  UI[SwiftUI: Tabs Sol AR · Noche · Mapa · Localizaciones]

  LOC --> SE
  SE --> ARC
  ME --> ARC
  LOC --> ARC
  MOT --> REN
  ARC --> REN
  CAL --> REN
  ARC -- fotograma + depth --> NS
  NS --> CI
  NS --> CL
  CL -- créditos --> ST
  UI --> ARC
  UI --> NS
  UI --> SD
```

**Decisiones:**

- **SolarEngine** es Foundation puro, con structs `Sendable` y sin estado: `position(at:lat:lon:)`, `day(containing:...)` → `SolarDay` y `path(for:...)` → `[SunPathPoint]`. En el MVP irá como paquete SPM propio, con tests en CI sin simulador.
- **Render AR:**
  - El prototipo usa SceneKit porque es lo más seguro de compilar (`ARSCNView`). Pero **SceneKit está *soft-deprecated* desde la WWDC25**.
  - Para el MVP se recomienda un **overlay 2D en SwiftUI `Canvas`**: se proyectan los vectores sol/luna con `ARCamera.projectPoint(_:orientation:viewportSize:)` y la etiqueta y el grosor de línea quedan siempre nítidos.
  - El mismo código sirve con CoreMotion para la vista sin AR, así que **no hace falta ningún motor 3D**. RealityKit solo tendría sentido si se añaden sombras 3D.
- **Esfera celeste:** dirección = (cos e·sin A, sin e, −cos e·cos A) en el mundo ARKit. Se recentra en la cámara en cada frame y la calibración rota el nodo o la matriz en Y por −Δ.
- **NightSimulator:** es un protocolo con `simulateNight(_:look:) async throws -> UIImage` y dos backends.
  - El on-device expone `render(CIImage) -> CIImage`, así que se puede reutilizar en directo (`MTKView`/`CIContext` con Metal) y en vídeo (`AVVideoComposition(asset:applyingCIFiltersWithHandler:)`).
  - El cloud pasa siempre por un backend propio (Cloudflare Worker o Firebase Function) que valida el recibo o los créditos, limita el ritmo de peticiones y oculta las claves.
- **Persistencia:** SwiftData `ScoutSpot` (las imágenes como `.externalStorage`) más CloudKit. Los ajustes van en `@AppStorage`.
- **Concurrencia:** el cálculo solar va en una tarea en segundo plano (~144 puntos por día, despreciable) y Core Image va fuera del hilo principal.

---

## 5. Prototipo

**Ubicación:** `apps/02-sun-ar-night/Prototipo/`. Los pasos detallados están en `Prototipo/README.md`.

**Cómo abrirlo:**

```bash
brew install xcodegen && cd Prototipo && xcodegen generate && open SunARNight.xcodeproj
# Tests del motor solar sin simulador:  swift test      Validación numérica: python3 tools/validate_solar.py
```

**Qué hace:**
- `SolarEngine.swift` (solo Foundation):
  - posición (azimut y elevación aparente y geométrica);
  - mediodía solar, orto y ocaso;
  - golden y blue hour de mañana y tarde, crepúsculos civil, náutico y astronómico;
  - casos polares;
  - trayectoria diaria con marcas horarias y fase de luz.
- `ARSunController` / `ARSunPathView`:
  - sesión ARKit `.gravityAndHeading` con fallback a `.gravity` si falla la brújula;
  - trayectoria del día coloreada (día, golden, blue), marcas «14h», sol a la hora elegida, horizonte y N/E/S/O;
  - selector de fecha y hora y panel SwiftUI con horas clave;
  - aviso de `headingAccuracy`;
  - **«Calibrar con el sol»**;
  - captura del fotograma limpio + LiDAR → pestaña Noche;
  - guardar la localización.
- `NightSimulator` (protocolo) + `CoreImageNightSimulator`:
  - cadena real `CIExposureAdjust` → `CITemperatureAndTint` → `CIColorMatrix` (Purkinje) → `CIColorControls` → `CIBlendWithMask` (cielo) → profundidad → estrellas (`CIRandomGenerator`) → `CIVignette` → grano;
  - `CoreMLSkySegmenter` se activa si se añade un modelo al bundle;
  - vista antes/después con cortinilla y deslizadores de look, y guardado en Fotos.
- `CloudNightSimulator`: stub con el contrato app→backend y las llamadas documentadas a fal.ai, Gemini y OpenAI. Sin configurar devuelve `notConfigured`.
- `ScoutSpot` (SwiftData) y la lista de localizaciones.
- Tests XCTest (`SolarEngineTests`): Meeus, ejemplo NREL SPA, posiciones en Madrid y Sídney frente a SPA, eventos de los solsticios en Madrid, golden y blue hour, Tromsø (sol de medianoche y noche polar) y muestreo de la trayectoria.

**Validación del algoritmo solar** (`tools/validate_solar.py`, port 1:1 a Python, comparado con NREL SPA vía pvlib 0.16.1):

| Prueba | Resultado |
|---|---|
| Meeus ej. 25.a: declinación aparente −7,78500° | −7,78507° (Δ 0,00007°) |
| Meeus ej. 28.a: ecuación del tiempo 13,710 min | 13,711 min |
| Ejemplo NREL SPA (Golden, CO, 17-10-2003): cénit 50,11162°, azimut 194,34024° | Δ cénit −0,003°, Δ azimut +0,002° |
| 1718 instantes 2024–2026 en Madrid, Tromsø, Sídney, Quito y Los Ángeles (elevación > 2°) | Máx. Δ elevación **0,015°**, máx. separación angular **0,015°** |
| Cruces de −0,833°, ±6°, −4°, −6°, −12° y −18° (7 casos) | La elevación SPA en el instante calculado coincide con el umbral ±0,015° |
| Orto, ocaso y tránsito frente a `sun_rise_set_transit_spa` | ≤ 0,2 min. Excepción: ocaso en Los Ángeles a −1,0 min, porque ese método de pvlib usa el día UTC; el cruce sí está verificado a ±0,015° |
| **Madrid, 21-06-2025 (CEST)** | Amanecer **06:44**, ocaso **21:48**, mediodía 14:16 (73,03°), golden tarde **21:07–22:08**, blue **22:08–22:21** |

**Qué falta:**
- **Compilar en Xcode y probar en un iPhone.** Se escribió sin compilador y está revisado a mano con APIs existentes; cabe esperar algún ajuste menor.
- Verificar en el dispositivo el sentido de `CITemperatureAndTint` y el signo de la calibración.
- Zona horaria del lugar, Luna, mapa, modelo de cielo empaquetado, backend real, StoreKit, overlay 2D en lugar de SceneKit, filtro en directo sobre la cámara y exportar PDF.

---

## 6. Estimación de esfuerzo, costes de API y riesgos

**Esfuerzo del MVP (1 dev iOS senior):**

| Bloque | Semanas |
|---|---|
| Motor solar + Luna + zona horaria del lugar, con tests | 1 |
| Vista AR (overlay 2D proyectado), calibración sol/referencia, fallback CoreMotion | 2,5 |
| Planificador MapKit + deslizador temporal + alertas | 1,5 |
| Noche on-device: cadena CI en directo (Metal), modelo de cielo, presets, LiDAR, exportar | 2 |
| IA premium: backend proxy, benchmark de proveedores, StoreKit 2 + créditos, App Attest, consentimiento | 2 |
| SwiftData + CloudKit, localizaciones, PDF de hoja de rodaje | 1 |
| Pruebas de campo de precisión, QA de dispositivos, onboarding, ES/EN, App Store | 2 |
| **Total** | **≈ 12 semanas (rango 10–14)** |

**Coste de API por usuario y mes** (supuesto: 0,04 $ por render, más ~5 % de reintentos y regeneraciones):

| Perfil | Renders/mes | Coste/mes |
|---|---|---|
| Usuario gratis (3 renders de prueba, una sola vez) | 3 | 0,12 $ (único) |
| Pro casual | 10 | ~0,42 $ |
| Pro+ (tope de 40 incluidos) | 40 | ~1,7 $ |
| Pro+ intensivo con packs extra | 100 | ~4,2 $ (cubierto por los packs) |

- Media esperada por usuario de pago: **~0,5–1,5 $/mes**.
- Backend (Workers/Functions + almacenamiento temporal): < 0,02 $/usuario/mes.
- La parte on-device no tiene coste variable.

**Riesgos principales:**

1. **Mercado (principal).** La AR del sol ya está en los visores que usan los profesionales: Artemis/Helios, Cadrage y Lightframer, todos en 2026. La simulación nocturna se copia fácilmente con un filtro. El nicho de pago es pequeño (DoPs, location scouts, fotógrafos) y está acostumbrado al pago único.
2. **Fidelidad de la IA.** Google admite que el cambio día→noche puede quedar poco natural. Si la IA altera la geometría o «inventa» luces, el profesional deja de confiar. Mitigación: benchmark previo, siempre antes/después y venderlo como previsualización.
3. **Precisión de la brújula.** Sin calibración, la trayectoria se desvía. Mitigación: calibración obligatoria y visible, e indicador de precisión.
4. **Volatilidad de las APIs.** Hay retiradas de modelos (gpt-image-1 en octubre de 2026, gemini-2.5-flash-image en marzo de 2027) y cambios de precio. Mitigación: backend con varios proveedores intercambiables.
5. **Privacidad y RGPD.** Se envían imágenes de localizaciones a terceros. Hace falta consentimiento, no guardar nada en el proveedor y no enviar coordenadas.
6. **Plataforma.** SceneKit está *soft-deprecated*, así que hay que migrar (de ahí el overlay 2D). `ImageCreator` está deprecado: no apostar por APIs generativas de Apple.

---

## 7. Fuentes

**Competencia**
- Sun Seeker (App Store): https://apps.apple.com/us/app/sun-seeker-sunlight-tracker/id330247123 · precio y valoración (agregador): https://apppricinglab.com/app/apple/330247123 · https://appshunter.io/ios/topics/sun-seeker
- Sun Seeker – Track Sunlight (otro desarrollador): https://apps.apple.com/app/id6757196901
- Sun Surveyor: https://apps.apple.com/us/app/id525176875 · Lite: https://apps.apple.com/us/app/sun-surveyor-lite/id552754407
- Helios Pro: https://apps.apple.com/us/app/-/id1187474993 · https://apps.apple.com/lv/app/helios-pro/id1187474993
- PhotoPills: https://apps.apple.com/es/app/photopills/id596026805?l=en-GB · https://apppricinglab.com/app/apple/596026805
- Sunlitt: https://apps.apple.com/us/app/sunlitt/id1628751457?l=en · https://appshunter.io/ios/topics/sunlitt
- Ephemeris: https://apps.apple.com/am/app/id1488277219?l=en-gb
- Lightframer Pro: https://apps.apple.com/us/app/lightframer-pro/id6758417364 · https://nofilmschool.com/lightframer-pro
- Artemis y Cadrage añaden seguimiento solar (2026): https://www.cined.com/artemis-and-cadrage-add-sun-tracking-directors-viewfinder-apps-converge-on-sun-position-pre-vis/ · https://www.newsshooter.com/2026/07/24/cadrage-directors-viewfinder-app-now-includes-sun-tracking/
- DOPro: https://apps.apple.com/us/app/-/id6755942845
- Día→noche de consumo: https://apps.apple.com/us/app/-/id6753907705 · https://apps.apple.com/mr/app/dark-studio/id1618497131

**ARKit / sensores**
- `.gravityAndHeading` (definición de ejes): https://docs.unity3d.com/Packages/com.unity.xr.arkit@5.0/api/UnityEngine.XR.ARKit.ARWorldAlignment.html · https://dev.epicgames.com/documentation/unreal-engine/API/Runtime/AugmentedReality/EARWorldAlignment
- Problemas de rumbo en ARKit (foros de Apple): https://developer.apple.com/forums/thread/789410 · https://developer.apple.com/forums/thread/739065 · https://developer.apple.com/forums/thread/94273
- ARGeoTracking: https://developer.apple.com/documentation/arkit/argeotrackingconfiguration · https://developer.apple.com/forums/thread/654417 · https://developer.apple.com/videos/play/wwdc2021/10073
- CoreMotion `xTrueNorthZVertical`: https://developer.apple.com/documentation/coremotion/cmattitudereferenceframe · `CMDeviceMotion.heading`: https://developer.apple.com/documentation/coremotion/cmdevicemotion/heading
- `CLHeading.headingAccuracy`: https://developer.apple.com/documentation/corelocation/clheading/headingaccuracy · errores de `trueHeading`: https://developer.apple.com/forums/thread/113165
- SceneKit *soft-deprecated* (WWDC25): https://developer.apple.com/videos/play/wwdc2025/288/ · https://developer.apple.com/forums/thread/795520 · https://developer.apple.com/documentation/realitykit/bringing-your-scenekit-projects-to-realitykit

**Cálculo solar**
- NOAA Solar Calculation Details: https://gml.noaa.gov/grad/solcalc/calcdetails.html · ecuaciones: https://gml.noaa.gov/grad/solcalc/solareqns.PDF
- NREL SPA: https://midcdmz.nrel.gov/spa/ · informe técnico: https://docs.nrel.gov/docs/fy10osti/47681.pdf · https://www.osti.gov/doecode/biblio/29117
- pvlib (implementación de SPA usada para validar): https://pvlib-python.readthedocs.io/
- Golden y blue hour: https://www.timeanddate.com/astronomy/golden-hour.html · https://www.timeanddate.com/astronomy/blue-hour.html · https://en.wikipedia.org/wiki/Golden_hour_(photography)
- Librerías Swift: https://github.com/ceeK/Solar · https://github.com/Sunlitt/SunKit · https://swiftpackageregistry.com/Timac/SunCalc

**Simulación nocturna**
- Day for night (técnica, Purkinje, −2 stops, cielo): https://en.wikipedia.org/wiki/Day_for_night · https://www.videomaker.com/how-to/lighting/lighting-design/day-for-night-shooting-shooting-night-scenes-on-a-budget/ · https://www.cined.com/sunlight-in-disguise-ways-to-approach-day-for-night-scenes/
- Core ML Models (DeepLabV3): https://developer.apple.com/machine-learning/models/ · modelo de cielo MIT: https://huggingface.co/twistlabs/fotometis-sky · conversión: https://apple.github.io/coremltools/docs-guides/source/convert-a-pytorch-segmentation-model.html
- apple/ml-stable-diffusion (benchmarks iPhone): https://github.com/apple/ml-stable-diffusion · https://machinelearning.apple.com/research/stable-diffusion-coreml-apple-silicon · https://dev.to/alichherawalla/how-to-run-stable-diffusion-on-your-iphone-on-device-ai-image-generation-3he7
- Image Playground / `ImageCreator` (estilos y deprecación): https://developer.apple.com/documentation/imageplayground/imagecreator · https://9to5mac.com/2025/04/08/ios-184-adds-new-image-playground-style-with-apple-intelligence/ · https://developer.apple.com/videos/play/wwdc2026/375
- OpenAI gpt-image-1 / 1.5 / mini: https://developers.openai.com/api/docs/models/gpt-image-1 · https://developers.openai.com/api/docs/models/gpt-image-1.5 · gpt-image-2: https://wavespeed.ai/blog/posts/gpt-image-2-pricing-2026/ · https://community.openai.com/t/openai-must-document-the-input-image-pricing-of-gpt-image-2-so-i-did/1382940
- Gemini 2.5 Flash Image: https://developers.googleblog.com/en/introducing-gemini-2-5-flash-image/ · retirada y sucesor: https://www.myarchitectai.com/blog/nano-banana-api-pricing · limitación día→noche: https://deepmind.google/models/gemini-image/flash-lite/
- FLUX.1 Kontext: https://fal.ai/models/fal-ai/flux-pro/kontext · https://help.bfl.ai/articles/7986977817-what-are-the-costs-associated-with-using-your-models · https://docs.bfl.ai/quick_start/pricing.md · Kontext [dev]: https://prodia.com/pricing

> Nota: en este entorno solo estuvo disponible la búsqueda web. La descarga directa de las páginas, incluidas las de apps.apple.com y cined.com, estaba bloqueada por la red. Los precios y valoraciones proceden de los resúmenes de búsqueda y de agregadores, y varían según la tienda. Conviene revisarlos antes de decidir.
