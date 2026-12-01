import SwiftUI

/// Pantalla principal del monitor: cuadrícula de cámaras + barra de REC global.
@MainActor
struct MonitorGridView: View {
    let onExit: () -> Void

    @State private var model = AppModel()
    @State private var showingAdd = false
    @State private var settingsTile: CameraTile?
    @State private var confirmStopAll = false

    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if model.tiles.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(model.tiles) { tile in
                            CameraTileView(tile: tile)
                                .onTapGesture {
                                    Task { await model.toggleRecording(tile) }
                                }
                                .contextMenu {
                                    Button("Ajustes ISO / WB", systemImage: "slider.horizontal.3") {
                                        settingsTile = tile
                                    }
                                    Button("Quitar", systemImage: "trash", role: .destructive) {
                                        model.remove(tile)
                                    }
                                }
                        }
                    }
                    .padding(12)
                }
            }
            .background(Color.black)
            .navigationTitle("Multicam")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Rol", systemImage: "arrow.left.arrow.right") {
                        model.stopMonitorServices()
                        onExit()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Añadir", systemImage: "plus") { showingAdd = true }
                }
            }
            .safeAreaInset(edge: .bottom) { globalRecordBar }
            .sheet(isPresented: $showingAdd) {
                AddCameraView(model: model)
            }
            .sheet(item: $settingsTile) { tile in
                CameraSettingsSheet(tile: tile, model: model)
                    .presentationDetents([.medium])
            }
            .confirmationDialog("¿Parar TODAS las cámaras?", isPresented: $confirmStopAll, titleVisibility: .visible) {
                Button("Parar todas", role: .destructive) {
                    Task { await model.setRecordingAll(false) }
                }
            }
            .onAppear { model.startMonitorServices() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "video.badge.plus")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Sin cámaras")
                .font(.title2.bold())
            Text("Abre la app en otro iPhone en modo Cámara (aparece solo), añade una GoPro o carga cámaras de demo.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Cargar 4 cámaras demo") { model.addMockCameras() }
                .buttonStyle(.borderedProminent)
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    private var globalRecordBar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(model.recordingCount)/\(model.tiles.count) grabando")
                    .font(.headline.monospacedDigit())
                Text("\(model.connectedCount) conectadas")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                confirmStopAll = true
            } label: {
                Label("STOP", systemImage: "stop.fill")
                    .font(.headline)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.bordered)
            .disabled(model.recordingCount == 0)

            Button {
                Task { await model.setRecordingAll(true) }
            } label: {
                Label("REC TODAS", systemImage: "record.circle")
                    .font(.headline)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(model.connectedCount == 0)
        }
        .padding()
        .background(.ultraThinMaterial)
    }
}
