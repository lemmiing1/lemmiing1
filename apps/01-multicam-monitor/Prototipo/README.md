# Prototipo – Multicam Monitor (iOS 17+, SwiftUI)

Prototipo mínimo para validar la arquitectura de la app: **un protocolo `CameraDriver` común** y varios drivers
(iPhone remoto por Multipeer, GoPro por HTTP/BLE, Sony y DJI como stubs, cámaras demo).

> Escrito sin compilador (el entorno de generación era Linux sin Xcode). El código usa solo APIs públicas
> de iOS 17 y se ha revisado a mano; es posible que el primer build pida algún ajuste menor.

## Cómo generarlo y abrirlo

```bash
brew install xcodegen
cd Prototipo
xcodegen generate
open MulticamMonitor.xcodeproj
```

1. En *Signing & Capabilities* elige tu equipo (o rellena `DEVELOPMENT_TEAM` en `project.yml`).
2. Para probar la UI sin hardware: ejecuta en el simulador → rol **Monitor** → «Cargar 4 cámaras demo».
3. Para probar iPhone→iPhone (necesita 2 dispositivos reales):
   - Dispositivo A (iPad o iPhone): rol **Monitor**.
   - Dispositivo B (iPhone): rol **Cámara**. Acepta permisos de cámara y red local.
   - B aparece solo en la cuadrícula de A (Multipeer). Toca el tile para REC/STOP, mantén pulsado para ISO/WB.
   - Los `.mov` quedan en *Archivos → En mi iPhone → Multicam*.
4. GoPro por Wi-Fi (modo AP): une el iPad a la Wi-Fi de la GoPro (activada desde GoPro Quik o el menú de la
   cámara), y añade «GoPro Wi-Fi» con `10.5.5.9:8080`. Verás REC, batería y espacio (sin live view).
5. GoPro por BLE: «GoPro BLE» → espera a que aparezca → tócala. La primera vez la GoPro debe estar en modo
   emparejamiento. Solo REC/STOP.

## Estructura

```
Prototipo/
├── project.yml                      # XcodeGen (iOS 17, Info.plist con permisos)
└── MulticamMonitor/
    ├── App/
    │   ├── MulticamMonitorApp.swift # @main, selección de rol
    │   ├── AppModel.swift           # modo monitor: tiles, REC global (TaskGroup), Multipeer
    │   └── CameraNodeModel.swift    # modo cámara: captura + red
    ├── Core/CameraDriver.swift      # protocolo común, estado, capacidades, EventChannel (AsyncStream)
    ├── Drivers/
    │   ├── MockCameraDriver.swift   # cámaras simuladas
    │   ├── GoProHTTPClient.swift    # actor HTTP Open GoPro (AP o COHN https + Basic Auth)
    │   ├── GoProDriver.swift        # REC, estado (batería, espacio) por sondeo; BLE para REC
    │   ├── GoProBLEController.swift # CoreBluetooth: escaneo FEA6, Set Shutter
    │   └── SonyDriver.swift         # stubs documentados Sony (PTP/IP) y DJI (BLE R SDK)
    ├── PeerLink/
    │   ├── PeerSession.swift        # MultipeerConnectivity (control fiable + JPEG no fiable)
    │   ├── RemoteiPhoneDriver.swift # driver del monitor para un iPhone remoto
    │   └── CameraNodeController.swift # AVCaptureSession + AVAssetWriter + preview JPEG
    └── UI/                          # cuadrícula, tile, alta de cámaras, ajustes, vista cámara
```

## Qué falta (para el MVP)

- **Live view de GoPro** (MPEG-TS/H.264 por UDP 8554 → demux + VideoToolbox) y aprovisionamiento **COHN** por BLE (protobuf).
- **Sony**: implementación PTP/IP de *Camera Remote Command* (requiere registro y la doc oficial).
- **Preview iPhone en H.264/HEVC** con VTCompressionSession (ahora JPEG ~480 px, ~12 fps).
- Audio en la grabación del iPhone, rotación, perfiles de color, timecode compartido.
- Emparejamiento seguro de iPhones (código), persistencia de cámaras, reconexión automática.
- Tests unitarios de parsers (estado GoPro, mensajes Peer) y pruebas de campo con 5 cámaras.
