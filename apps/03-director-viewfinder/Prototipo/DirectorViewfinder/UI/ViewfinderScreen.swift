import AVFoundation
import SwiftUI
import UIKit

/// Pantalla principal (apaisada): preview + frame lines + controles.
@MainActor
struct ViewfinderScreen: View {
    @EnvironmentObject private var store: ShotStore
    @StateObject private var model: ViewfinderModel
    @StateObject private var camera = ViewfinderCamera()
    @StateObject private var location = LocationProvider()
    @AppStorage("copyToPhotos") private var copyToPhotos = false

    @State private var showSetup = false
    @State private var showList = false
    @State private var isSaving = false
    @State private var banner: Banner?

    struct Banner: Equatable {
        var text: String
        var isError: Bool
    }

    init(database: CameraDatabase) {
        _model = StateObject(wrappedValue: ViewfinderModel(database: database))
    }

    private var solution: LensMath.ViewfinderSolution? {
        camera.phoneLens.map { model.solution(for: $0) }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreviewView(camera: camera).ignoresSafeArea()

            if let lens = camera.phoneLens, let solution {
                GeometryReader { geo in
                    let videoRect = AVMakeRect(aspectRatio: CGSize(width: lens.aspect, height: 1),
                                               insideRect: CGRect(origin: .zero, size: geo.size))
                    FrameLinesOverlay(videoRect: videoRect, solution: solution,
                                      captureAspect: model.fieldOfView.desqueezedAspect,
                                      deliveryAspect: model.delivery.value)
                }
                .ignoresSafeArea()
            }

            HStack(alignment: .top) {
                infoPanel
                Spacer()
                controls
            }
            .padding()

            if let banner {
                VStack {
                    Spacer()
                    Label(banner.text, systemImage: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.callout.bold())
                        .padding(10)
                        .background(banner.isError ? Color.red : Color.green.opacity(0.85), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(.bottom, 24)
                }
                .transition(.opacity)
            }

            stateOverlay
        }
        .statusBarHidden()
        .onAppear {
            camera.start()
            location.start()
        }
        .onDisappear { camera.stop() }
        .onChange(of: solution?.zoomFactor, initial: true) { _, zoom in
            if let zoom { camera.setZoom(zoom) }
        }
        .sheet(isPresented: $showSetup) {
            SetupSheet(model: model, phoneLens: camera.phoneLens, copyToPhotos: $copyToPhotos)
        }
        .sheet(isPresented: $showList) {
            ShotListView()
        }
    }

    // MARK: - Subvistas

    private var infoPanel: some View {
        let f = model.fieldOfView
        return VStack(alignment: .leading, spacing: 4) {
            Button { showSetup = true } label: {
                Text(model.summary).font(.headline).lineLimit(1)
            }
            .foregroundStyle(.white)
            Text(String(format: "H %.1f° · V %.1f° · eq. FF %.0f mm", f.horizontal, f.vertical, model.horizontalEquivalentFF))
                .font(.caption.monospacedDigit())
            Text("\(model.delivery.name) · Esc. \(model.scene) Pl. \(model.shotLabel) T\(model.take)")
                .font(.caption)
            if let solution {
                Text(String(format: "Zoom móvil %.2fx", solution.zoomFactor)).font(.caption2)
                if solution.isOutOfRange {
                    Text("Más ancho que la cámara más angular del móvil: el recuadro rojo se sale")
                        .font(.caption2.bold()).foregroundStyle(.red)
                }
                if solution.exceedsMaxZoom {
                    Text("Supera el zoom máximo: recuadro reducido").font(.caption2.bold()).foregroundStyle(.orange)
                }
            }
            if model.vignettes {
                Text("La óptica no cubre este formato (viñeteo)").font(.caption2.bold()).foregroundStyle(.orange)
            }
            if model.dataIsUnverified {
                Text("Datos de sensor/óptica sin verificar").font(.caption2).foregroundStyle(.yellow)
            }
        }
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: 360, alignment: .leading)
    }

    private var controls: some View {
        VStack(spacing: 18) {
            Button { showList = true } label: {
                VStack(spacing: 2) {
                    Image(systemName: "rectangle.stack")
                    Text("\(store.shots.count)").font(.caption2)
                }
            }
            Button { model.stepFocal(+1) } label: { Image(systemName: "plus.magnifyingglass") }
            Text("\(Int(model.focalMM.rounded())) mm").font(.caption.bold())
            Button { model.stepFocal(-1) } label: { Image(systemName: "minus.magnifyingglass") }

            Button(action: capture) {
                ZStack {
                    Circle().stroke(.white, lineWidth: 3).frame(width: 64, height: 64)
                    Circle().fill(isSaving ? Color.gray : Color.white).frame(width: 52, height: 52)
                    if isSaving { ProgressView() }
                }
            }
            .disabled(isSaving || solution == nil)
            .accessibilityLabel("Capturar plano")

            Button { showSetup = true } label: { Image(systemName: "slider.horizontal.3") }
        }
        .font(.title2)
        .foregroundStyle(.white)
        .padding(10)
        .background(.black.opacity(0.35), in: Capsule())
    }

    @ViewBuilder
    private var stateOverlay: some View {
        switch camera.state {
        case .unauthorized:
            Text("Sin permiso de cámara. Actívalo en Ajustes > Privacidad > Cámara.")
                .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        case .failed(let message):
            Text("Error de cámara: \(message)")
                .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        default:
            EmptyView()
        }
    }

    // MARK: - Captura (guardar ANTES de confirmar)

    private func capture() {
        guard let solution else { return }
        isSaving = true
        let draft = model.makeShot(solution: solution, location: location.lastLocation)
        let captureAspect = model.fieldOfView.desqueezedAspect
        let deliveryAspect = model.delivery.value
        let wantsPhotos = copyToPhotos

        camera.capturePhoto { result in
            Task { @MainActor in
                switch result {
                case .failure(let error):
                    isSaving = false
                    show(Banner(text: "No se capturó: \(error.localizedDescription)", isError: true))
                case .success(let data):
                    do {
                        // 1-2: original + metadatos en disco (atómico). Solo entonces se confirma.
                        let saved = try await store.saveCaptured(originalData: data, shot: draft)
                        isSaving = false
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        show(Banner(text: "Guardado: \(saved.slateText)", isError: false))
                        model.advanceTake()

                        // 3-4: imagen encuadrada (derivada) en segundo plano.
                        let framed = await Task.detached(priority: .utility) {
                            FrameRenderer.framedJPEG(from: data,
                                                     frameWidthFraction: solution.frameWidthFraction,
                                                     frameHeightFraction: solution.frameHeightFraction,
                                                     captureAspect: captureAspect,
                                                     deliveryAspect: deliveryAspect)
                        }.value
                        if let framed { await store.attachFramedImage(framed, to: saved) }
                        if wantsPhotos {
                            let ok = await PhotoLibrarySaver.save(jpeg: framed ?? data)
                            if !ok { show(Banner(text: "Guardado en la app, pero no en Fotos (permiso)", isError: true)) }
                        }
                    } catch {
                        isSaving = false
                        UINotificationFeedbackGenerator().notificationOccurred(.error)
                        show(Banner(text: "NO GUARDADO: \(error.localizedDescription)", isError: true))
                    }
                }
            }
        }
    }

    private func show(_ newBanner: Banner) {
        withAnimation { banner = newBanner }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(newBanner.isError ? 4 : 2))
            if banner == newBanner { withAnimation { banner = nil } }
        }
    }
}
