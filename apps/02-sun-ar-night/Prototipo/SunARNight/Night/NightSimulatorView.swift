import CoreImage
import PhotosUI
import SwiftUI

/// Pestaña "Noche": elige foto (o recibe el fotograma AR), ajusta el look y compara antes/después.
struct NightSimulatorView: View {
    @EnvironmentObject private var appState: AppState

    enum Backend: String, CaseIterable, Identifiable {
        case onDevice = "Rápido"
        case cloud = "IA premium"
        var id: String { rawValue }
    }

    @State private var pickerItem: PhotosPickerItem?
    @State private var source: UIImage?
    @State private var depth: CIImage?
    @State private var result: UIImage?
    @State private var look = NightLook.moonlight
    @State private var split: CGFloat = 0.5
    @State private var backend: Backend = .onDevice
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var renderTask: Task<Void, Never>?

    private let onDevice = CoreImageNightSimulator()
    private let cloud = CloudNightSimulator(configuration: nil) // stub: sin backend configurado

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let source {
                        BeforeAfterView(before: source, after: result ?? source, split: $split)
                            .overlay(alignment: .topTrailing) { if isWorking { ProgressView().padding(8) } }
                    } else {
                        ContentUnavailableView("Sin imagen", systemImage: "photo",
                                               description: Text("Elige una foto o usa «Simular noche» en la vista AR."))
                            .frame(height: 280)
                    }

                    HStack {
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label("Elegir foto", systemImage: "photo.on.rectangle")
                        }
                        Spacer()
                        Button {
                            if let result { UIImageWriteToSavedPhotosAlbum(result, nil, nil, nil) }
                        } label: { Label("Guardar", systemImage: "square.and.arrow.down") }
                            .disabled(result == nil)
                    }

                    Picker("Motor", selection: $backend) {
                        ForEach(Backend.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(backend == .onDevice
                         ? "Core Image en el dispositivo · gratis · instantáneo"
                         : String(format: "IA generativa en la nube · ~%.3f $/imagen · 5–20 s · consume créditos",
                                  cloud.estimatedCostPerImageUSD))
                        .font(.caption).foregroundStyle(.secondary)

                    if let errorText { Text(errorText).font(.caption).foregroundStyle(.red) }

                    lookControls
                }
                .padding()
            }
            .navigationTitle("Simulación nocturna")
        }
        .onChange(of: pickerItem) { loadPickedImage() }
        .onChange(of: look) { scheduleRender() }
        .onChange(of: backend) { scheduleRender() }
        .onReceive(appState.$nightSource) { image in
            guard let image else { return }
            source = image.normalized(maxDimension: 1600)
            depth = appState.nightDepth
            appState.nightSource = nil
            scheduleRender()
        }
    }

    private var lookControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            slider("Exposición (EV)", value: $look.exposureEV, range: -4...0)
            slider("Balance tungsteno (K)", value: $look.tungstenBalanceKelvin, range: 2800...6500, format: "%.0f")
            slider("Tinte luna / Purkinje", value: $look.moonTint, range: 0...1)
            slider("Saturación", value: $look.saturation, range: 0...1)
            slider("Contraste", value: $look.contrast, range: 0.8...1.4)
            slider("Oscurecer cielo", value: $look.skyDarkening, range: 0...1)
            slider("Caída por distancia (LiDAR)", value: $look.depthFalloff, range: 0...1)
                .disabled(depth == nil)
            slider("Viñeta", value: $look.vignette, range: 0...2)
            slider("Grano", value: $look.grain, range: 0...1)
            Toggle("Estrellas (necesita máscara de cielo)", isOn: $look.addStars)
            Button("Restablecer look") { look = .moonlight }
        }
        .font(.caption)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        format: String = "%.2f") -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(title): \(String(format: format, value.wrappedValue))")
            Slider(value: value, in: range)
        }
    }

    @MainActor
    private func loadPickedImage() {
        guard let item = pickerItem else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                source = image.normalized(maxDimension: 1600)
                depth = nil
                scheduleRender()
            }
        }
    }

    /// Re-render con "debounce" sencillo: cancela el anterior.
    @MainActor
    private func scheduleRender() {
        guard let source else { return }
        renderTask?.cancel()
        let input = NightInput(image: source, depth: depth, skyMask: nil)
        let look = look
        let simulator: NightSimulator
        if backend == .onDevice { simulator = onDevice } else { simulator = cloud }
        renderTask = Task {
            if backend == .onDevice { try? await Task.sleep(nanoseconds: 60_000_000) }
            guard !Task.isCancelled else { return }
            isWorking = true
            defer { isWorking = false }
            do {
                let image = try await simulator.simulateNight(input, look: look)
                guard !Task.isCancelled else { return }
                result = image
                errorText = nil
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

/// Comparador antes/después con cortinilla arrastrable.
struct BeforeAfterView: View {
    let before: UIImage
    let after: UIImage
    @Binding var split: CGFloat

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Image(uiImage: before).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                Image(uiImage: after).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: geo.size.width * split)
                    }
                Rectangle().fill(.white).frame(width: 2)
                    .offset(x: geo.size.width * split - 1)
                HStack {
                    Text("NOCHE").padding(4).background(.black.opacity(0.5))
                    Spacer()
                    Text("DÍA").padding(4).background(.black.opacity(0.5))
                }
                .font(.caption2.bold()).foregroundStyle(.white)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(6)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                split = min(1, max(0, value.location.x / geo.size.width))
            })
        }
        .aspectRatio(before.size.width / max(before.size.height, 1), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
