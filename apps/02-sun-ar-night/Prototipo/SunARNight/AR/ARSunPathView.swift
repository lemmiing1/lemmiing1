import ARKit
import SwiftData
import SwiftUI

/// Envuelve el ARSCNView del controlador.
struct ARSunPathView: UIViewRepresentable {
    let controller: ARSunController

    func makeUIView(context: Context) -> ARSCNView { controller.sceneView }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}

/// Pantalla principal: AR + panel de horas clave.
struct SunARScreen: View {
    @EnvironmentObject private var location: LocationProvider
    @EnvironmentObject private var appState: AppState
    @Environment(\.modelContext) private var modelContext
    @StateObject private var ar = ARSunController()

    @State private var day: SolarDay?
    @State private var current: SolarPosition?
    @State private var showPanel = true
    @State private var savedBanner: String?

    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            ARSunPathView(controller: ar).ignoresSafeArea()

            // Retícula para calibrar con el sol real
            Image(systemName: "plus.circle")
                .font(.system(size: 34, weight: .thin))
                .foregroundStyle(.white.opacity(0.8))
                .allowsHitTesting(false)

            VStack(spacing: 8) {
                statusBar
                Spacer()
                if showPanel, let day {
                    SunTimesPanel(day: day, current: current, isFallbackLocation: location.location == nil)
                }
                controls
            }
            .padding()
        }
        .onAppear {
            location.start()
            ar.start()
            refresh()
        }
        .onDisappear { ar.pause() }
        .onReceive(location.$location) { _ in refresh() }
        .onReceive(timer) { _ in refresh() }
        .onChange(of: appState.selectedDate) { refresh() }
    }

    private var statusBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ar.statusMessage)
            if location.headingAccuracy < 0 || location.headingAccuracy > 15 {
                Text(location.headingAccuracy < 0
                     ? "Brújula sin calibrar: mueve el móvil en ocho"
                     : String(format: "Brújula imprecisa (±%.0f°): calibra con el sol", location.headingAccuracy))
                    .foregroundStyle(.yellow)
            }
            if ar.headingOffset != 0 {
                Text(String(format: "Calibración manual: %+.1f°", ar.headingOffset))
            }
            if let savedBanner { Text(savedBanner).foregroundStyle(.green) }
        }
        .font(.caption)
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var controls: some View {
        VStack(spacing: 8) {
            DatePicker("Fecha y hora", selection: $appState.selectedDate)
                .datePickerStyle(.compact)
                .labelsHidden()
            HStack {
                Button {
                    // Calibración con el sol REAL de este instante (no el de la fecha elegida)
                    let now = SolarEngine.position(at: Date(), latitude: coordinate.lat, longitude: coordinate.lon)
                    ar.calibrate(toSunAzimuth: now.azimuth)
                } label: { Label("Calibrar con el sol", systemImage: "scope") }
                    .disabled(!SolarEngine.position(at: Date(), latitude: coordinate.lat,
                                                    longitude: coordinate.lon).isAboveHorizon)
                Button { ar.setHeadingOffset(0) } label: { Image(systemName: "arrow.counterclockwise") }
                Button { showPanel.toggle() } label: { Image(systemName: showPanel ? "chevron.down" : "chevron.up") }
            }
            HStack {
                Button {
                    if let frame = ar.captureFrame() {
                        appState.sendToNightSimulator(image: frame.image, depth: frame.depth)
                    }
                } label: { Label("Simular noche", systemImage: "moon.stars") }
                Button(action: saveSpot) { Label("Guardar", systemImage: "mappin.and.ellipse") }
            }
        }
        .buttonStyle(.borderedProminent)
        .font(.callout)
    }

    private var coordinate: (lat: Double, lon: Double) {
        if let c = location.location?.coordinate { return (c.latitude, c.longitude) }
        return (40.4168, -3.7038) // Madrid por defecto hasta tener GPS
    }

    private func refresh() {
        let (lat, lon) = coordinate
        let tz = TimeZone.current // MVP: zona horaria del lugar vía CLGeocoder (placemark.timeZone)
        let instant = appState.selectedDate
        day = SolarEngine.day(containing: instant, latitude: lat, longitude: lon, timeZone: tz)
        let pos = SolarEngine.position(at: instant, latitude: lat, longitude: lon)
        current = pos
        let path = SolarEngine.path(for: instant, latitude: lat, longitude: lon, timeZone: tz, stepMinutes: 10)
        ar.update(path: path, current: pos)
    }

    private func saveSpot() {
        let (lat, lon) = coordinate
        let spot = ScoutSpot(name: "Localización \(Date().formatted(date: .abbreviated, time: .shortened))",
                             latitude: lat, longitude: lon,
                             plannedDate: appState.selectedDate, headingOffset: ar.headingOffset)
        if let pointing = ar.cameraPointing() { spot.cameraAzimuth = pointing.azimuth }
        modelContext.insert(spot)
        savedBanner = "Guardado"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { savedBanner = nil }
    }
}
