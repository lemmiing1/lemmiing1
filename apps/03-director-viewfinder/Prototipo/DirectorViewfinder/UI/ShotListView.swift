import SwiftUI
import UIKit

/// Lista de planos guardados + exportación PDF/CSV con ShareLink.
@MainActor
struct ShotListView: View {
    @EnvironmentObject private var store: ShotStore
    @Environment(\.dismiss) private var dismiss
    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var isExporting = false

    var body: some View {
        NavigationStack {
            List {
                if let exportURL {
                    Section {
                        ShareLink(item: exportURL) {
                            Label("Compartir \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                if let message = exportError ?? store.lastError {
                    Section { Text(message).foregroundStyle(.red).font(.footnote) }
                }
                Section("\(store.shots.count) planos") {
                    ForEach(store.shots.reversed()) { shot in
                        NavigationLink {
                            ShotDetailView(shot: shot)
                        } label: {
                            ShotRow(shot: shot, imageURL: store.displayImageURL(for: shot))
                        }
                    }
                    .onDelete { offsets in
                        let reversed = Array(store.shots.reversed())
                        for i in offsets { store.moveToTrash(reversed[i]) }
                    }
                }
            }
            .navigationTitle("Shot list")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Storyboard PDF") { export(pdf: true) }
                        Button("Shot list CSV") { export(pdf: false) }
                    } label: {
                        if isExporting { ProgressView() } else { Label("Exportar", systemImage: "doc.richtext") }
                    }
                    .disabled(store.shots.isEmpty || isExporting)
                }
            }
        }
    }

    private func export(pdf: Bool) {
        isExporting = true
        exportError = nil
        let shots = store.shots
        let urls = Dictionary(uniqueKeysWithValues: shots.map { ($0.id, store.displayImageURL(for: $0)) })
        let title = shots.first?.project.isEmpty == false ? shots[0].project : "Storyboard"
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    if pdf {
                        return try Exporter.writePDF(shots: shots, title: title, imageURL: { urls[$0.id]! })
                    }
                    return try Exporter.writeCSV(shots: shots)
                }.value
                exportURL = url
            } catch {
                exportError = "Error al exportar: \(error.localizedDescription)"
            }
            isExporting = false
        }
    }
}

struct ShotRow: View {
    let shot: Shot
    let imageURL: URL
    @State private var thumb: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumb {
                    Image(uiImage: thumb).resizable().scaledToFit()
                } else {
                    Rectangle().fill(.gray.opacity(0.3))
                }
            }
            .frame(width: 96, height: 54)
            VStack(alignment: .leading, spacing: 2) {
                Text(shot.slateText).font(.headline)
                Text("\(shot.cameraName) · \(Int(shot.focalLengthMM.rounded())) mm · \(shot.deliveryAspectName)")
                    .font(.caption)
                Text(shot.createdAt, style: .date).font(.caption2).foregroundStyle(.secondary)
                if shot.recovered {
                    Text("Recuperado").font(.caption2.bold()).foregroundStyle(.orange)
                }
            }
        }
        .task(id: imageURL) {
            let url = imageURL
            thumb = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 192, height: 108))
            }.value
        }
    }
}

@MainActor
struct ShotDetailView: View {
    @EnvironmentObject private var store: ShotStore
    @State var shot: Shot
    @State private var image: UIImage?

    var body: some View {
        Form {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            }
            Section("Claqueta") {
                TextField("Escena", text: $shot.scene)
                TextField("Plano", text: $shot.shotLabel)
                TextField("Toma", text: $shot.take)
                TextField("Notas", text: $shot.notes, axis: .vertical)
            }
            Section("Técnico") {
                LabeledContent("Cámara", value: shot.cameraName)
                LabeledContent("Modo", value: shot.modeName)
                LabeledContent("Óptica", value: shot.lensName)
                LabeledContent("Focal", value: String(format: "%.0f mm", shot.focalLengthMM))
                LabeledContent("FOV H/V", value: String(format: "%.1f° / %.1f°", shot.horizontalFOV, shot.verticalFOV))
                if let lat = shot.latitude, let lon = shot.longitude {
                    LabeledContent("GPS", value: String(format: "%.5f, %.5f", lat, lon))
                }
            }
        }
        .navigationTitle(shot.slateText)
        .toolbar {
            Button("Guardar") { store.update(shot) }
        }
        .task {
            let url = store.displayImageURL(for: shot)
            image = await Task.detached { UIImage(contentsOfFile: url.path) }.value
        }
    }
}
