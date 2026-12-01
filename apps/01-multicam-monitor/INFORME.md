# APP 1 – Multicam Monitor · Informe de exploración

> Ver en directo y controlar varias cámaras desde iPhone/iPad (REC, ISO, WB, batería, tarjeta).
> Caso de uso: videógrafo en la cabina de un DJ con 3-5 cámaras repartidas por una discoteca.
> Fecha de la investigación: 1 de diciembre de 2026. Las cifras de terceros llevan su fuente en §7.

**Resumen en una línea:** viable con **Sony + GoPro + iPhone**; **DJI es bloqueante para live view y casi bloqueante para control**;
la mezcla de marcas es un diferencial real, pero menos exclusivo de lo que parecía (Director Mode, nov-2026, ya mezcla Sony y Canon).

**Sobre el "FX5":** existe. Sony anunció la **FX5** el 22-jul-2026 (Cinema Line, 5K open gate, X-OCN interno, ~4.899 $),
con Wi-Fi 6 (2,4/5/6 GHz), Bluetooth 5.3 y puerto LAN. En las listas de modelos del Camera Remote SDK que encontré **todavía no aparece**,
así que su soporte por terceros está **sin confirmar**. Se mantienen FX3/FX30/FX6 como objetivo seguro.

---

## 1. Viabilidad técnica

### 1.1 Tabla por marca

| Marca / modelos | Control por BLE | Control por Wi-Fi | Live view | Multi-cámara simultánea | SDK / licencia | Veredicto |
|---|---|---|---|---|---|---|
| **Sony** A1, FX3, FX30, FX6 (FX5 por confirmar) | ❌ No documentado para terceros (BLE solo para mandos Sony / emparejado de Creators' App) | ✅ **Camera Remote Command**: extensión de PTP con **PTP-IP** (Wi-Fi y LAN) desde la v2024.1.0. Independiente del SO: Sony indica que vale para iOS/Android | ✅ Por PTP (fotogramas JPEG por petición). Latencia de referencia: **~110-130 ms por Wi-Fi** (dato del desarrollador de Director Mode para Sony/Canon). Resolución sin verificar (depende del modelo y del ajuste de calidad de live view) | ✅ Cámaras en modo estación (STA) contra un router común. Sony Monitor & Control ya lo hace (iPad/Mac, hasta 20 con plan de pago; **iPhone limitado a 2**) | **Camera Remote Command**: gratuito, con registro y licencia, **se permite vender la app**. El **Camera Remote SDK (C++) no sirve**: solo Windows/macOS/Linux. La Camera Remote API antigua está **cerrada** y no cubre estos modelos. Aviso: los comandos "PTP 2" pueden dejar de funcionar en algunos modelos desde 2027 | ⚠️→✅ **Viable, pero es lo más caro**: hay que escribir una pila PTP/IP propia en Swift y gestionar la "Access Authentication" |
| **GoPro** HERO9-13 (COHN: HERO12/13) | ✅ **Open GoPro BLE** (REC, modos, ajustes, estado). Hasta 4 conexiones BLE simultáneas por cámara; el iPhone puede conectarse a varias GoPro a la vez | ✅ HTTP (`/gopro/camera/shutter/start`, `/gopro/camera/state`…). **Modo AP**: la GoPro crea su propia Wi-Fi y solo admite 1 cliente Wi-Fi → **1 GoPro a la vez**. **COHN** (HERO12/13): la GoPro se une al router por HTTPS + Basic Auth → **varias GoPro** en la misma red | ⚠️ Preview = H.264 en MPEG-TS por UDP (puerto 8554), latencia mínima ~210 ms. Documentada para el cliente conectado por AP/USB; **no he encontrado confirmación de que funcione por COHN**. Alternativa documentada en red de infraestructura: livestream RTMP (latencia de segundos, necesita un servidor RTMP) | ✅ control (BLE o COHN) / ⚠️ live view de varias a la vez | **Open GoPro**: API pública y abierta, con SDKs y ejemplos de código abierto en GitHub | ✅ **control** / ⚠️ **live view** (un spike decide si la preview UDP funciona por COHN) |
| **DJI** Osmo Action 4 / 5 Pro / 6, Osmo 360 | ⚠️ No hay SDK público, pero DJI publica en GitHub un **demo oficial (ESP32-C6)** del protocolo "R SDK" por BLE para Osmo 360 y Action 6/5 Pro/4 (REC, GPS). Mandos de terceros (STARTRC, Bitsky) lo usan. Licencia por confirmar; hay informes de comandos que no responden | ❌ No hay API Wi-Fi pública | ❌ Solo dentro de DJI Mimo, o livestream desde Mimo hacia plataformas (latencia de segundos) | ⚠️ Solo REC por BLE (alcance corto) | DJI Mobile SDK = drones/gimbals, **no cubre Osmo**. Sin "Osmo SDK" | ⚠️ **Fase 2, solo REC/estado por BLE** |
| **DJI** Osmo Pocket 3 | ❌ No aparece en el demo; sin protocolo documentado | ❌ | ❌ | ❌ | — | ❌ **Bloqueante** |
| **iPhone** como cámara (app propia) | ✅ (no hace falta) | ✅ App propia en modo "cámara": AVFoundation + VideoToolbox + Multipeer o Network.framework (Bonjour) | ✅ H.264/HEVC 720p con latencia baja (objetivo <200 ms); JPEG en el prototipo | ✅ Multipeer: 8 pares por sesión (monitor + 7). Con Network.framework no hay ese límite | APIs públicas de Apple | ✅ **Lo más viable** (pero Blackmagic Camera ya lo hace gratis entre iPhones) |

### 1.2 Bloqueantes claros

1. **DJI sin live view para terceros, nunca.** No hay API Wi-Fi pública. Con suerte, REC por BLE en Action 4/5 Pro/6 y Osmo 360, portando el protocolo del demo de DJI (revisar la licencia). **Osmo Pocket 3: sin control posible** salvo ingeniería inversa, que no es aceptable para un producto.
2. **El iPhone/iPad solo se une a una Wi-Fi a la vez.** Toda cámara que solo funcione como punto de acceso (GoPro HERO9-11 sin COHN, DJI) **no puede convivir por Wi-Fi** con las demás. Hace falta que todas estén en **modo estación contra un router común**: Sony sí, GoPro HERO12/13 con COHN sí, las demás no.
3. **GoPro: live view simultánea de varias cámaras no garantizada.** COHN resuelve el control de varias GoPro, pero la preview de baja latencia está documentada para el cliente en AP/USB. Si por COHN no funciona, la GoPro queda en **solo control**, o con un RTMP de varios segundos de latencia que no sirve para encuadrar.
4. **Sony: hay que escribir la pila PTP/IP.** Es factible (Sony lo documenta y permite uso comercial), pero tiene coste alto. Además: autenticación de acceso, diferencias entre modelos y firmwares, retirada de PTP 2 en 2027 y **FX5 aún no listada**.
5. **No es un bloqueo, pero condiciona:** la grabación **siempre** ocurre en la tarjeta de cada cámara. La app es un mando y un monitor; si cae la Wi-Fi, las cámaras deben seguir grabando (nunca parar por timeout).

### 1.3 Topología de red realista en una discoteca

```
                    ┌──────────────── Cabina DJ ────────────────┐
                    │  iPad (monitor)  ──Wi-Fi 5 GHz──┐         │
                    │                                  ▼         │
                    │        Router de viaje Wi-Fi 6 (5 GHz,     │
                    │        canal fijo 36-48, sin Internet)    │
                    │         │LAN            ▲      ▲          │
                    └─────────┼───────────────┼──────┼──────────┘
                    cable     │      Wi-Fi STA│      │Wi-Fi STA (COHN)
                    ┌─────────▼──┐  ┌─────────┴─┐ ┌──┴────────┐  ┌───────────────┐
                    │ Sony FX5   │  │ Sony FX3/ │ │ GoPro 13  │  │ iPhone cámara │
                    │ (LAN)      │  │ A1 (Wi-Fi)│ │ (COHN)    │  │ (Wi-Fi o AWDL)│
                    └────────────┘  └───────────┘ └───────────┘  └───────────────┘
                    GoPro HERO9-11 / DJI Osmo: solo BLE (REC) y solo si están a pocos metros de la cabina
```

- **Router de viaje dedicado** (tipo GL.iNet, Wi-Fi 6), elevado y con línea de visión a la pista, en **5 GHz con canal fijo** (evita DFS para no sufrir cortes por radar) y sin Internet. El desarrollador de Director Mode recomienda un AP dedicado de 5 GHz; uno Wi-Fi 6 con 300-400 Mbps reales basta para 4 cámaras.
- **2,4 GHz está saturado** en una discoteca: cientos de móviles, BLE, controladores DMX/LED inalámbricos y algunos micros. Además **el público absorbe mucha señal** (el cuerpo humano atenúa 2,4 y 5 GHz), y la pista llena empeora todo respecto a la prueba con la sala vacía.
- **BLE**: alcance práctico de 10-20 m con línea de visión, mucho menos a través de gente. Solo sirve para cámaras cerca de la cabina o como canal de reserva para REC/STOP.
- **Cable cuando se pueda**: la FX5 tiene puerto LAN. Sony también lista conexión por LAN con cable para FX3, FX30 y FX6 (con adaptador USB-LAN; hay que verificar el modelo de adaptador). Una cámara fija en un balcón con cable al router es la opción más fiable.
- **Ancho de banda**: 5 previews a 1-4 Mbps cada una (JPEG Sony / H.264 720p iPhone) suman menos de 25 Mbps. Es asumible; el problema es la **interferencia y la latencia**, no el caudal.
- **iOS**: hace falta el permiso de **Red local** (`NSLocalNetworkUsageDescription` + `NSBonjourServices`). El entitlement de multicast solo sería necesario si se usa broadcast o multicast UDP; la preview GoPro es unicast.

---

## 2. Competencia y precio objetivo

| App | Desarrollador | Cámaras | Multi-cámara | Precio / modelo | Notas |
|---|---|---|---|---|---|
| **Sony Monitor & Control** | Sony | Solo Sony: FX6, FX3, FX2, FX30, varios Alpha, Burano… | iPad/Mac sí (hasta 20 con plan de pago); **iPhone máx. 2** | App gratis + suscripción Creators' Cloud: Basic ~4,99 $/mes (49,99 $/año, hasta 4 cámaras según la web de EE. UU.); Premium ~22,99 $/mes o 229,90 $/año (multicámara en Mac, hasta 20) | Referencia de calidad en Sony; cerrada a otras marcas. Precios regionales variables (DE: Premium 21,99 €/mes) |
| **Director Mode** | Claudio Ripalti (indie, Florencia), nov-2026 | **Canon** (Cinema EOS, EOS R) + **Sony** (Alpha, FX), **mezclables** | Hasta 4 (USB-C + Wi-Fi) | Basic gratis (1 cámara por Wi-Fi); Pro **29,99 $ pago único** (precio de lanzamiento) | **El competidor más directo.** Latencia ~30-40 ms por USB y ~110-130 ms por Wi-Fi. No soporta GoPro, DJI ni iPhone |
| **FieldMonitor** | Desarrollador indie | Canon, Panasonic, Sony (las de Imaging Edge Mobile), Teradek | Orientado a 1 cámara | **19,99 $ pago único** | Live view ~640×360; no soporta cámaras de cine ni videocámaras; sin reproducción |
| **Monitor+** | HON IN UN (**no es de Accsoon**) | Solo Sony (Wi-Fi: a1, FX3, FX30, a7S III, a7 IV…; por USB, más modelos) | 1 cámara por dispositivo | Gratis + Pro **19,99 $** | Accsoon tiene su propia app, **Accsoon SEE**, ligada a su hardware (SeeMo, CineView) |
| **Blackmagic Camera** | Blackmagic Design | **iPhones** con la app (y control de cámaras Blackmagic) | Hasta 9 vistas en el controlador | **Gratis** | Cubre gratis el caso "varios iPhones" |
| **Mavis Studio + Mavis Camera** | Mavis Broadcast | iPhones con Mavis Camera + fuentes NDI | Hasta 4 iPhones | Compra dentro de la app (Pro Pack ~14,99 $ en 2025) | Enfocado a realización en directo |
| **HydraPro** / **Multi Camera Control for GoPro** | Indies | Solo GoPro | Hasta 8 (HydraPro); REC por BLE, preview solo de 1 | 19,99 $ / 8,99 $ | Demuestra demanda de "varias GoPro" y el límite de la preview |
| **Canon Multi-Camera Control** | Canon | Solo Canon Cinema EOS | Sí | Gratis | — |

**Lectura del mercado:**
- El hueco "**GoPro + iPhone + Sony en una sola pantalla**" sigue sin cubrir. Pero el valor diferencial se apoya en GoPro (live view limitada) e iPhone (gratis en Blackmagic), y **DJI no se puede ofrecer**.
- Director Mode demuestra que un indie puede mezclar Sony y Canon en iOS con PTP. También marca el precio: **~30 $ de pago único**.

**Precio objetivo propuesto:**
- **Gratis**: 1 cámara de cada tipo y cámaras demo (para probar en casa).
- **Pro – pago único 39,99 €** (precio de lanzamiento 29,99 €), con cámaras ilimitadas, REC global, alertas y perfiles de evento. Va en línea con Director Mode, FieldMonitor y HydraPro.
- Opcional en el futuro: **suscripción "Pro Live" 4,99 €/mes o 39,99 €/año** si se añaden grabación de proxies en el iPad, multiview a monitor externo o NDI/SRT. Es un nicho pequeño: **no conviene apostar por suscripción** sin funciones de servidor.

---

## 3. Alcance del MVP

**Principio:** cubrir el caso de la discoteca con lo que es técnicamente sólido y **dejar DJI fuera** del MVP.

**Entra:**
1. **iPhone como cámara + iPad/iPhone como monitor** (misma app, dos roles): preview H.264 720p a baja latencia, REC/STOP, ISO, WB, obturación, batería, espacio libre y grabación local HEVC. Con esto el producto ya funciona sin hardware de terceros.
2. **GoPro HERO12/13 por COHN**: aprovisionamiento dentro de la app (BLE → unir al router), REC/STOP, estado (batería, SD, tiempo restante, grabando) y ajustes básicos. **Preview si el spike de la semana 1 confirma UDP por COHN**; si no, solo control y un aviso claro en la UI.
3. **GoPro HERO9-11 por BLE**: solo REC/STOP y estado. Sin live view.
4. **Sony FX3 / FX30 / A1 / FX6** por **PTP/IP (Camera Remote Command)**: REC, ISO, WB, batería, soporte y live view. La FX5 entra cuando Sony la añada a la lista o se pruebe en el banco.
5. **Cuadrícula multicámara** (2×2, 3×2, foco a pantalla completa) con **tally** (borde rojo), **REC/STOP global** en paralelo y **alertas** (batería <20 %, tarjeta <10 min, cámara caída, REC no confirmado).
6. **Perfiles de evento**: lista de cámaras, router y nombres por sala; reconexión automática.

**No entra (y por qué):**
- **DJI** (cualquier modelo): sin API Wi-Fi ni live view. REC por BLE para Action 4/5 Pro/6 y 360 queda para la **fase 2**, si la licencia del demo lo permite. **Pocket 3 no tendrá soporte.**
- **Grabar los flujos en el iPad** (ISO record, proxies): la calidad de la preview no lo justifica y complica mucho.
- **Reproducción o descarga de clips**, timecode compartido o genlock: para sincronizar, mejor el timecode de cámara o el audio en postproducción.
- **Canon, Panasonic y Blackmagic**: ya cubiertos por otros; posible ampliación (Canon también usa PTP/IP).
- **Android y Mac**.

---

## 4. Arquitectura Swift/SwiftUI nativa

### 4.1 Módulos (paquetes Swift Package Manager)

| Módulo | Responsabilidad | Frameworks |
|---|---|---|
| `CameraCore` | Protocolo `CameraDriver`, `CameraStatus`, `CameraCapabilities`, errores y `CameraHub` (registro y REC global) | Swift Concurrency |
| `PeerLink` | Rol cámara y rol monitor del iPhone: descubrimiento Bonjour, control (TCP) y vídeo (UDP/QUIC) | Network (MVP) / MultipeerConnectivity (prototipo) |
| `MediaPipeline` | Codificar preview (VTCompressionSession H.264), decodificar (VTDecompressionSession o `AVSampleBufferDisplayLayer`), JPEG→CGImage, demux MPEG-TS | VideoToolbox, AVFoundation, CoreMedia, ImageIO |
| `CaptureNode` | AVCaptureSession, AVAssetWriter, controles manuales (ISO, WB, obturación) | AVFoundation |
| `GoProKit` | BLE (TLV + protobuf), HTTP/COHN, sondeo de estado y preview UDP | CoreBluetooth, Network, Foundation |
| `SonyPTPIP` | Pila PTP/IP (canal de comandos + eventos), extensión Sony, propiedades y live view | Network (`NWConnection` TCP) |
| `DJIKit` (fase 2) | Protocolo BLE R SDK: REC y estado | CoreBluetooth |
| `AppUI` | SwiftUI: cuadrícula, tiles, alertas, perfiles | SwiftUI, Observation, SwiftData |

### 4.2 Protocolo común

```swift
@MainActor
protocol CameraDriver: AnyObject {
    var id: UUID { get }
    var displayName: String { get }
    var brand: CameraBrand { get }
    var capabilities: CameraCapabilities { get }      // la UI oculta lo no soportado
    var statusUpdates: AsyncStream<CameraStatus> { get }
    var previewUpdates: AsyncStream<CGImage> { get }  // MVP: AsyncStream<CMSampleBuffer> para H.264
    func connect() async throws
    func disconnect() async
    func startRecording() async throws
    func stopRecording() async throws
    func apply(_ setting: CameraSetting) async throws
}
```

### 4.3 Concurrencia

- **UI y estado observable en el `@MainActor`** (`@Observable AppModel`, `CameraTile`).
- **Cada transporte es un `actor`**: `GoProHTTPClient` (ya en el prototipo), `SonyPTPSession` (IDs de transacción, cola de comandos, canal de eventos) y `PeerConnection`. Así se serializa el acceso al socket sin locks.
- **Salidas como `AsyncStream`** (`bufferingNewest(1)` para estado y vídeo): si la UI va lenta, se descartan frames viejos en lugar de acumular latencia.
- **REC global con `withTaskGroup`**: todos los comandos salen en paralelo. El desfase entre cámaras se mide y se muestra.
- **Vídeo fuera del main thread**: decodificación en colas de VideoToolbox o en una cola serie por cámara; al main solo llega el frame listo o el `CMSampleBuffer` para un `AVSampleBufferDisplayLayer`.
- **Callbacks de frameworks antiguos** (CoreBluetooth, Multipeer, AVCapture): delegado con `nonisolated` y salto explícito al actor (`MainActor.assumeIsolated` si la cola es la principal; si no, `Task { @MainActor in … }`).

### 4.4 Diagrama

```mermaid
flowchart LR
  subgraph UI[AppUI · MainActor]
    Grid[MonitorGridView] --> Hub[AppModel / CameraHub]
    Tile[CameraTileView] --> Hub
  end
  Hub -->|any CameraDriver| D1[RemoteiPhoneDriver]
  Hub --> D2[GoProDriver]
  Hub --> D3[SonyDriver]
  Hub --> D4[DJIDriver · fase 2]
  D1 --> PL[PeerLink · Network/Multipeer]
  D2 --> GK[GoProKit · actor HTTP + CoreBluetooth]
  D3 --> SP[SonyPTPIP · actor NWConnection]
  D4 --> DK[DJIKit · CoreBluetooth]
  PL --> MP[MediaPipeline · VideoToolbox]
  GK --> MP
  SP --> MP
  PL <-.Wi-Fi/AWDL.-> Node[iPhone en modo cámara · CaptureNode AVFoundation]
  GK <-.COHN Wi-Fi / BLE.-> GoPro[(GoPro)]
  SP <-.PTP/IP Wi-Fi/LAN.-> Sony[(Sony FX/Alpha)]
  DK <-.BLE.-> Osmo[(DJI Osmo)]
```

### 4.5 Decisiones clave

- **Multipeer o Network.framework.** Multipeer simplifica el prototipo (descubrimiento, cifrado y AWDL incluidos), pero tiene un límite de 8 pares y poco control del transporte. En el MVP: `NWListener` + `NWBrowser` (Bonjour `_mcmon-cam._tcp`), **TCP para control** y **UDP para vídeo** (o QUIC con datagramas).
- **Preview iPhone:** VTCompressionSession en H.264 Baseline/Main, 720p, 2 Mbps, GOP corto y `RealTime=true`. En el monitor, `AVSampleBufferDisplayLayer` (decodifica por hardware sin copiar a CGImage).
- **Live view Sony:** JPEG por petición en bucle (PTP GetObject del handle de live view). Los fps y la resolución reales están por medir en el spike. Se decodifica con ImageIO.
- **Preview GoPro:** recibir UDP con `NWConnection`, demux MPEG-TS (PAT/PMT/PES → NAL H.264), `CMVideoFormatDescriptionCreateFromH264ParameterSets` y después `AVSampleBufferDisplayLayer`.
- **Seguridad:** emparejamiento por código entre monitor y cámaras iPhone; *pinning* del certificado COHN; credenciales Sony y GoPro en el Keychain.

---

## 5. Prototipo

**Ubicación:** `Prototipo/` (XcodeGen, iOS 17+, SwiftUI, Swift 5.9+, ~2.200 líneas). Instrucciones en `Prototipo/README.md`:

```bash
brew install xcodegen && cd Prototipo && xcodegen generate && open MulticamMonitor.xcodeproj
```

**Qué hace:**
- **Selección de rol** al arrancar: *Monitor* o *Cámara*.
- **Monitor**: cuadrícula adaptable de tiles (preview 16:9, nombre, marca, REC con contador, batería, tarjeta, ISO y WB), toque para REC/STOP por cámara, menú contextual con ajustes ISO/WB, **REC TODAS / STOP** global (TaskGroup) y alta de cámaras.
- **iPhone como cámara (real)**: AVCaptureSession 1080p, **grabación con AVAssetWriter** (.mov en Archivos), **preview JPEG ~480 px a ~12 fps** por MultipeerConnectivity, órdenes REC/ISO/WB desde el monitor y estado cada segundo (batería, espacio, ISO, WB, tiempo de REC). El monitor detecta los iPhones automáticamente.
- **GoPro por HTTP (real, sin live view)**: `GoProHTTPClient` (actor) con `/gopro/camera/state`, `/gopro/camera/shutter/start|stop` y `/gopro/camera/keep_alive`. Funciona en modo AP (`10.5.5.9:8080`) o COHN (https + Basic Auth). Sondea batería (estado 70), espacio (54), grabando (10) y tiempo restante (35).
- **GoPro por BLE (real, solo REC)**: escaneo del servicio `FEA6`, conexión y Set Shutter (`03 01 01 01/00`) en `GP-0072`.
- **Sony y DJI**: stubs documentados que muestran "No implementado" en el tile.
- **Cámaras demo**: 4 cámaras simuladas con preview animada para probar la UI en el simulador.

**Qué falta:** live view GoPro (demux TS), aprovisionamiento COHN, pila Sony PTP/IP, preview H.264, audio y rotación en el iPhone cámara, emparejamiento seguro, persistencia, reconexión y tests.

**Aviso:** **no se ha compilado** (este entorno es Linux sin Xcode). Se usaron solo APIs públicas de iOS 17, revisadas a mano, con `SWIFT_STRICT_CONCURRENCY=minimal`. Los IDs de estado GoPro y los bytes BLE salen de la spec Open GoPro: conviene **validarlos con una cámara real**. Si el primer build da algún error, será menor (firmas o aislamiento de actores).

---

## 6. Estimación de esfuerzo del MVP y riesgos

**1 desarrollador iOS senior, a tiempo completo:**

| Bloque | Semanas |
|---|---|
| Spikes de riesgo (semana 1-2): preview GoPro por COHN, PTP/IP Sony con FX3/A1 reales, RF en una sala real | 2 |
| Fundaciones: CameraCore, UI (cuadrícula, tiles, foco, alertas), persistencia con SwiftData, perfiles | 2 |
| iPhone cámara + monitor: Network.framework, H.264 con VideoToolbox, controles manuales, audio, reconexión | 3 |
| GoProKit: BLE TLV + protobuf, aprovisionamiento COHN, HTTP, estado y preview UDP/TS si es viable | 3,5 |
| SonyPTPIP: pila PTP/IP, autenticación, propiedades (ISO, WB, batería, soporte, REC), live view y 3-4 modelos | 6 |
| Robustez y pruebas de campo (2 bolos reales), rendimiento con 5 previews y temperatura del iPad | 2 |
| Pulido, onboarding de red, compras dentro de la app, App Store | 1,5 |
| **Total** | **≈ 20 semanas (≈ 5 meses)** |

Sin Sony el MVP baja a **~13 semanas**, pero pierde su razón de ser (las cámaras "serias" del usuario son Sony).
Presupuesto de hardware de prueba: al menos 1 Sony (FX3 o A1), 1 GoPro 12/13, 1 GoPro 9-11, 2 iPhones, 1 iPad y 1 router Wi-Fi 6. Lo ideal es acceso a FX5, FX6 y FX30.

**Riesgos principales (de mayor a menor):**
1. **RF en la discoteca llena**: cortes de preview y comandos perdidos. Mitigación: router dedicado en 5 GHz, cable donde se pueda, BLE de reserva para REC, confirmación de REC por estado (no solo por la respuesta HTTP) y alertas visibles.
2. **Sony PTP/IP**: coste y fragilidad entre modelos y firmwares, Access Authentication, retirada de PTP 2 en 2027 y FX5 sin listar. Mitigación: spike temprano y empezar por FX3 y A1.
3. **GoPro sin preview por COHN**: el diferencial "ver la GoPro" se reduce a "controlar la GoPro". Mitigación: decidir con el spike y comunicarlo con honestidad.
4. **Mercado**: Director Mode (29,99 $) llegó en noviembre de 2026 y puede añadir más marcas; Sony mejora Monitor & Control; Blackmagic Camera resuelve gratis lo de los iPhones. El nicho es pequeño y el ticket bajo.
5. **DJI fuera**: muchos videógrafos de eventos usan Pocket 3 u Osmo Action, y no habrá live view de DJI.
6. **Térmica y batería**: iPhone grabando y codificando preview a la vez; iPad decodificando 5 flujos durante horas. Conviene alimentación externa.

**Notas:** viabilidad técnica **6/10** · oportunidad de mercado **5/10**.

---

## 7. Fuentes

**Sony**
- Camera Remote Toolkit (SDK): https://support.d-imaging.sony.co.jp/app/sdk/en/index.html
- Camera Remote SDK, licencia: https://support.d-imaging.sony.co.jp/app/sdk/licenseagreement/en.html
- Camera Remote Command (PTP, PTP-IP): https://support.d-imaging.sony.co.jp/app/cameraremotecommand/en/index.html
- Sony: control remoto por PTP con extensión propietaria: https://www.sony.eu/presscentre/sony-enables-remote-control-of-a-wide-camera-range-through-iso-ptp-protocol-through-proprietary-extension
- Actualización Camera Remote Command (FX6, Burano, PTP-IP): https://pro.sony/ue_US/press/sdk-update-camera-remote-command
- Sony Japón (PTP independiente del SO, iOS/Android): https://www.sony.jp/camera-biz/command/
- Cierre de la Camera Remote API antigua: https://www.mynewsdesk.com/sony-europe/pressreleases/sony-expands-imaging-eco-system-with-launch-of-new-camera-remote-software-development-kit-2971459
- Ampliación de modelos del SDK: https://www.sony.eu/presscentre/sony-expands-functionality-of-camera-remote-sdk-and-increases-range-of-compatible-models
- Monitor & Control (App Store): https://apps.apple.com/us/app/sony-monitor-control/id1643900558
- Monitor & Control (Creators' Cloud, planes): https://creatorscloud.sony.net/catalog/en-us/monitorcontrol/index.html
- Monitor & Control, multivista de 20 cámaras y precios: https://digitalproduction.com/2025/09/13/sony-updates-monitor-control-and-creators-app-add-20-camera-multi-view-cloud-workflow/
- heise, multicámara de pago en Mac: https://heise.de/-10622768
- Cámaras y métodos de conexión de Monitor & Control: https://helpguide.sony.net/promobile/mc/v1/en/contents/supported_camera.html
- Wi-Fi 5 GHz y router como AP (FX3): https://www.sony-asia.com/electronics/support/camcorders-and-video-cameras-interchangeable-lens-camcorders/ilme-fx3/articles/CCMC99008
- FX5, nota de prensa: https://www.sony.eu/presscentre/sony-launches-the-fx5-a-cinema-line-camera-with-a-newly-developed-image-sensor-open-gate-recording-formats-internal-raw-recording-and-enhanced-operability
- FX5, especificaciones (Wi-Fi 6, BT 5.3): https://www.sony.com.my/electronics/interchangeable-lens-cameras/ilme-fx5/specifications
- FX5 en PetaPixel: https://petapixel.com/2026/07/22/sony-fx5-has-a-new-sensor-open-gate-internal-raw-and-so-much-more/
- FX5, precio: https://www.diyphotography.net/sony-fx5-a-game-changer-for-filmmakers/

**GoPro**
- Open GoPro (inicio): https://gopro.github.io/OpenGoPro
- Open GoPro, API HTTP: https://gopro.github.io/OpenGoPro/http
- Open GoPro, FAQ (1 cliente Wi-Fi, 4 BLE, COHN, latencia 210 ms, UDP 8554): https://gopro.github.io/OpenGoPro/faq
- COHN: https://gopro.github.io/OpenGoPro/ble/features/cohn.html
- Tutorial COHN: https://gopro.github.io/OpenGoPro/tutorials/cohn
- Tutorial de comandos Wi-Fi: https://gopro.github.io/OpenGoPro/tutorials/send-wifi-commands
- Livestreaming (RTMP en modo estación): https://gopro.github.io/OpenGoPro/ble/features/live_streaming.html
- Gestión de estado (busy/encoding): https://gopro.github.io/OpenGoPro/ble/protocol/state_management.html
- Repositorio: https://github.com/gopro/OpenGoPro
- SDK comunitario para multicámara COHN: https://pypi.org/project/gopro-sdk-py/
- Multi Camera Control for GoPro: https://apps.apple.com/us/app/id1449808197
- HydraPro: https://apps.apple.com/us/app/hydrapro/id6472098315

**DJI**
- Demo oficial Osmo GPS Controller (protocolo BLE R SDK; enlace a un mirror, comprobar en github.com/dji-sdk): https://github-users.yhajoa.workers.dev/dji-sdk/Osmo-GPS-Controller-Demo
- Hilo en Garmin sobre control BLE de la Osmo Action 5 Pro: https://forums.garmin.com/developer/connect-iq/f/discussion/441821/garmin-connect-iq-widget-epix-pro-gen-2-controlling-dji-osmo-action-5-pro-over-ble
- DJI Mobile SDK (drones/gimbals): https://developer.dji.com/mobile-sdk/documentation/introduction/mobile_sdk_introduction.html
- Mando GPS Bluetooth Osmo Action (compatibilidad): https://store.dji.com/product/osmo-action-gps-bluetooth-remote-controller
- FAQ Osmo Action 6 (livestream, Mimo): https://www.dji.com/osmo-action-6/faq
- FAQ Osmo Pocket 3 (control solo con Mimo): https://dji.com/osmo-pocket-3/faq
- Foro DJI, Pocket 3 sin Mimo: https://forum.dji.com/thread-303138-1-1.html

**Competencia**
- Director Mode en PetaPixel: https://petapixel.com/2026/11/09/new-iphone-and-ipad-app-lets-filmmakers-control-up-to-four-canon-and-sony-cameras-at-once/
- Director Mode en Newsshooter: https://www.newsshooter.com/2026/11/07/director-mode-multicamera-production-app-is-now-available-on-the-apple-app-store/
- Director Mode en Videomaker: https://www.videomaker.com/news/director-mode-controls-four-canon-and-sony-cameras-from-iphone/?amp=1
- Director Mode en No Film School: https://nofilmschool.com/director-mode-app
- Director Mode en CineD (latencias y router): https://www.cined.com/?p=446586
- FieldMonitor: https://apps.apple.com/us/app/fieldmonitor/id1101913786
- Monitor+ (HON IN UN): https://apps.apple.com/app/id1554619768
- Accsoon SEE: https://apps.apple.com/us/app/accsoon-see/id6443441166
- Blackmagic Camera 2.0 multicámara: https://petapixel.com/2024/08/06/blackmagic-camera-app-update-adds-multi-cam-control-and-monitoring
- Blackmagic Camera (especificaciones): https://www.blackmagicdesign.com/products/blackmagiccamera/techspecs/W-APP-01
- Mavis Studio: https://apps.apple.com/us/app/mavis-studio-live-production/id6752835260
- Canon Multi-Camera Control: https://www.usa.canon.com/mobile-apps/multi-camera-control

> Limitación de la investigación: no se pudo abrir directamente apps.apple.com ni newsshooter.com (el entorno lo bloquea).
> Los datos de esas páginas proceden de los resúmenes de búsqueda. No se pudieron obtener **valoraciones (estrellas/nº de reseñas)** fiables; precios y valoraciones deben revisarse en la App Store de España antes de decidir.
