# Resumen: 3 ideas de apps iOS para filmmakers profesionales

Fecha: 1 de diciembre de 2026 · Cada app la investigó un subagente distinto, en paralelo. Los informes completos están en:

| App | Informe | Prototipo |
|---|---|---|
| 1 · Multicam Monitor | [`apps/01-multicam-monitor/INFORME.md`](apps/01-multicam-monitor/INFORME.md) | [`Prototipo/`](apps/01-multicam-monitor/Prototipo/) |
| 2 · Sol en AR + noche | [`apps/02-sun-ar-night/INFORME.md`](apps/02-sun-ar-night/INFORME.md) | [`Prototipo/`](apps/02-sun-ar-night/Prototipo/) |
| 3 · Visor de director | [`apps/03-director-viewfinder/INFORME.md`](apps/03-director-viewfinder/INFORME.md) | [`Prototipo/`](apps/03-director-viewfinder/Prototipo/) |

> **Limitaciones de este estudio**
> - **Ningún prototipo se ha compilado.** Se generaron en un contenedor Linux sin Xcode ni compilador de Swift. El código está revisado a mano y usa APIs reales, pero conviene esperar algún retoque al compilarlo por primera vez (`brew install xcodegen && xcodegen generate`, ver el README de cada prototipo).
> - **Lo que sí está validado** son los cálculos, portados a Python: el algoritmo solar de la app 2 frente a NREL SPA (pvlib), y la óptica y la base de datos de la app 3 (29 casos de campo de visión más la coherencia de los datos). He vuelto a ejecutar los tres scripts y pasan.
> - **Precios y valoraciones de la competencia** vienen de buscadores y agregadores, porque la red de esta sesión bloqueaba apps.apple.com. Conviene comprobarlos en la App Store española antes de fijar el precio.

---

## 1. Comparativa

| | **1 · Multicam Monitor** | **2 · Sol AR + noche** | **3 · Visor de director** |
|---|---|---|---|
| **Viabilidad técnica** | 6/10 | 7,5/10 | 8/10 |
| **Oportunidad de mercado** | 5/10 | 5/10 | 4/10 |
| **Esfuerzo del MVP** (1 dev iOS senior) | ~20 semanas (~13 sin Sony) | ~12 semanas (10–14) | ~12,5 semanas (~10,5 sin iCloud) |
| **Bloqueante duro** | **Sí, DJI**: no hay vista en directo para terceros y el Osmo Pocket 3 no se puede controlar. | No. | No. |
| **Bloqueantes blandos** | Solo una Wi-Fi a la vez en el iPhone, así que hace falta un router común (no vale para GoPro HERO9-11 ni para DJI). No está confirmada la vista en directo de varias GoPro a la vez, ni el soporte de la FX5 en el SDK. Hay que programar en Swift todo el protocolo de Sony. | Precisión de la brújula: de 3 a 10° sin calibrar y de 1 a 2° calibrando con el sol. La IA no es determinista. | Hay que recalibrar cada modelo nuevo de iPhone y mantener la base de datos. No se pueden simular focales más anchas que la ultra gran angular (unos 13,6 mm en full frame). |
| **Diferencial** | Mezclar Sony, GoPro e iPhone en una sola app. DJI queda fuera. | **Simular la noche**: ningún competidor lo hace. | Guardado fiable, cuando Artemis pierde fotos, y precio más bajo. |
| **Competidor más peligroso** | Director Mode (Sony + Canon, 4 cámaras, 29,99 $) y Blackmagic Camera (gratis, varios iPhones). | PhotoPills y Sun Seeker. Cadrage y Artemis ya añadieron el sol en 2026. | Cadrage (19,99 €, 4,8★, 341 valoraciones). |
| **Precio objetivo** | Gratis con 1 cámara de cada tipo · Pro de pago único a 39,99 € (29,99 € de lanzamiento) | Gratis · Pro de pago único a 14,99 € · Pro+ a 3,99 €/mes o 29,99 €/año con 40 renders de IA | Freemium · Pro de pago único a 14,99 € |
| **Ingresos recurrentes** | No. | **Sí**, por los créditos de IA (coste de unos 0,5–1,7 $/usuario/mes). | No. |
| **Prototipo** | ~2.200 líneas. Graba de verdad con un iPhone y lo ves en otro por Multipeer. GoPro funciona por HTTP y Bluetooth. Sony y DJI son esqueletos. | Motor solar validado (error ≤ 0,015°), vista AR de la trayectoria del sol, filtro de noche con Core Image y comparación antes/después. La IA en la nube es un esqueleto. | Cálculo óptico validado y una base de datos de 27 cámaras (79 modos) y 20 ópticas. Visor con frame lines, guardado atómico y exportación a PDF y CSV. |

### Viabilidad por marca en la app 1 (lo que más pesaba en la pregunta)

| Marca | Control | Vista en directo | Varias a la vez | Vía |
|---|---|---|---|---|
| Sony A1 / FX3 / FX30 / FX6 | ✅ | ✅ | ✅ | *Camera Remote Command* por PTP/IP: gratis y se puede usar en apps de pago. El Camera Remote SDK en C++ no sirve en iOS. |
| Sony FX5 | ❓ | ❓ | ❓ | Existe (anunciada en julio de 2026), pero aún no figura en las listas del SDK. |
| GoPro HERO12/13 | ✅ | ⚠️ | ⚠️ | Open GoPro con COHN, que permite unirlas a un router común. |
| GoPro HERO9-11 | ✅ solo por Bluetooth (REC y estado) | ❌ con varias | ❌ | Cada cámara crea su propia Wi-Fi. |
| DJI Osmo Action 4/5 Pro/6, Osmo 360 | ⚠️ solo REC por Bluetooth | ❌ | — | Demo oficial de DJI por Bluetooth, sin SDK público. |
| DJI Osmo Pocket 3 | ❌ | ❌ | — | No hay vía. |
| iPhone como cámara | ✅ | ✅ | ✅ | App propia con AVFoundation, VideoToolbox y Multipeer. |

---

## 2. Recomendación: construir primero la **app 2 (Sol en AR + noche)**

**Por qué la app 2:**

1. **Es la única con un diferencial que nadie tiene hoy.** Ninguno de los competidores (Sun Seeker, Sun Surveyor, Helios, PhotoPills, Sunlitt, Cadrage, Artemis) simula la noche. En la app 1, Director Mode ya mezcla marcas y DJI impide la promesa completa. En la app 3, Cadrage hace bien lo esencial.
2. **No tiene bloqueantes duros, y el riesgo técnico ya está resuelto.** El cálculo solar está validado contra NREL SPA con un error máximo de 0,015°. El filtro de noche en el dispositivo es gratis y tarda menos de 100 ms. Lo que queda por resolver (precisión de la brújula, fidelidad de la IA) se mitiga con producto: calibración obligatoria y presentar la noche como previsualización, no como referencia exacta.
3. **Es la única con ingresos recurrentes justificados.** Los créditos de IA cuestan unos 0,04 $ por imagen (FLUX.1 Kontext pro o Gemini 2.5 Flash Image) y sostienen una suscripción Pro+ sin que el precio se vea arbitrario. Las otras dos acaban en un pago único en un mercado de nicho.
4. **El MVP sale en la mitad de tiempo que el de la app 1:** unas 12 semanas frente a unas 20, sin depender del hardware de terceros (no hay que comprar 5 cámaras ni probar en una discoteca).

**Cómo mitigar su riesgo principal** (la AR del sol ya es un producto común y el filtro de noche se copia fácilmente):
- La calidad de la noche hay que ganarla con máscara de cielo, profundidad LiDAR y presets bien hechos, y con la IA premium.
- **Fusionar la app 3 dentro de la app 2 como segunda fase.** Ambas comparten vista de cámara, ubicación, captura con metadatos y exportación a PDF. Un visor de director con el encuadre real del objetivo, la trayectoria del sol y una previsualización nocturna del mismo plano compite con Cadrage y Artemis, y les añade lo único que no tienen. Sola, la app 3 es la peor apuesta de mercado (4/10). Como módulo de la app 2 aporta unas 8 a 10 semanas de trabajo, porque gran parte ya existe en el prototipo.

**Qué hacer con la app 1:** no descartarla, pero no empezar por ella. Si el caso de la discoteca es tuyo, conviene **una prueba técnica de 1 o 2 semanas antes de comprometerse**:
1. ¿Se puede ver en directo a la vez a 2 o 3 GoPro HERO12/13 unidas al mismo router (COHN)?
2. ¿Llega la vista en directo de una Sony FX3 por PTP/IP desde Swift?
3. ¿Aguanta la Wi-Fi de 5 GHz de un router de viaje en una sala llena?

Si las tres salen bien, la app 1 con **Sony, GoPro e iPhone, sin DJI**, tiene un hueco real frente a Director Mode, que no tiene GoPro ni iPhone. Si alguna falla, el diferencial desaparece.

### Hoja de ruta propuesta

| Fase | Contenido | Duración aproximada |
|---|---|---|
| 0 | Compilar los 3 prototipos en Xcode, probar el de la app 2 en el campo y medir el error de la brújula. En paralelo, la prueba técnica de la app 1 si interesa. | 1–2 semanas |
| 1 | MVP de la app 2: sol y luna, AR con calibración, mapa, alertas, filtro de noche, IA premium con StoreKit 2 y backend, y localizaciones con iCloud. | ~12 semanas |
| 2 | Módulo de visor de director (de la app 3): base de datos de cámaras, encuadre real, shot list y exportación. | ~8–10 semanas |
| 3 | App 1, solo si la prueba técnica salió bien. | ~13–20 semanas |

---

## 3. Contenido del repositorio

```
RESUMEN.md                         ← este archivo
apps/
  01-multicam-monitor/
    INFORME.md                     viabilidad, competencia, MVP, arquitectura, esfuerzo, fuentes
    Prototipo/                     XcodeGen (project.yml) + SwiftUI, iOS 17
  02-sun-ar-night/
    INFORME.md
    Prototipo/                     XcodeGen + SwiftUI + tests XCTest
      tools/validate_solar.py      validación frente a NREL SPA / Meeus
  03-director-viewfinder/
    INFORME.md
    Prototipo/                     XcodeGen + SwiftUI + tests XCTest
      DirectorViewfinder/Resources/database.json   27 cámaras, 79 modos, 20 ópticas
      tools/validate_lensmath.py   29 casos de FOV
      tools/validate_database.py   coherencia de la base de datos
```

Para abrir cualquier prototipo en un Mac:

```bash
brew install xcodegen
cd apps/0X-.../Prototipo && xcodegen generate && open *.xcodeproj
```
