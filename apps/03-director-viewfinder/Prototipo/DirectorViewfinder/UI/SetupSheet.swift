import SwiftUI

/// Selección de cámara, modo, óptica, focal, aspect de entrega y claqueta.
@MainActor
struct SetupSheet: View {
    @ObservedObject var model: ViewfinderModel
    let phoneLens: LensMath.PhoneLens?
    @Binding var copyToPhotos: Bool
    @Environment(\.dismiss) private var dismiss

    private var brands: [String] {
        var seen: [String] = []
        for c in model.database.cameras where !seen.contains(c.brand) { seen.append(c.brand) }
        return seen
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Cámara") {
                    Picker("Cámara", selection: $model.cameraID) {
                        ForEach(brands, id: \.self) { brand in
                            Section(brand) {
                                ForEach(model.database.cameras.filter { $0.brand == brand }) { cam in
                                    Text(cam.model).tag(cam.id)
                                }
                            }
                        }
                    }
                    Picker("Modo", selection: $model.modeID) {
                        ForEach(model.camera.modes) { mode in
                            Text("\(mode.name) — \(String(format: "%.2f × %.2f mm", mode.widthMM, mode.heightMM))")
                                .tag(mode.id)
                        }
                    }
                }

                Section("Óptica") {
                    Picker("Set / zoom", selection: $model.lensID) {
                        ForEach(model.database.lenses) { lens in
                            Text(lens.displayName).tag(lens.id)
                        }
                    }
                    Picker("Focal", selection: $model.focalMM) {
                        ForEach(model.lens.selectableFocals, id: \.self) { f in
                            Text("\(Int(f.rounded())) mm").tag(f)
                        }
                    }
                    if model.lens.kind == .zoom, let range = model.lens.focalRange {
                        Slider(value: $model.focalMM, in: range.min...range.max, step: 1) {
                            Text("Focal")
                        }
                    }
                }

                Section("Entrega") {
                    Picker("Aspect ratio", selection: $model.deliveryID) {
                        ForEach(DeliveryAspect.all) { a in Text(a.name).tag(a.id) }
                    }
                }

                Section("Claqueta") {
                    TextField("Proyecto", text: $model.project)
                    TextField("Escena", text: $model.scene)
                    TextField("Plano", text: $model.shotLabel)
                    TextField("Toma", text: $model.take).keyboardType(.numberPad)
                    TextField("Notas para el próximo plano", text: $model.notes, axis: .vertical)
                }

                Section("Cálculo") {
                    let f = model.fieldOfView
                    LabeledContent("FOV horizontal", value: String(format: "%.2f°", f.horizontal))
                    LabeledContent("FOV vertical", value: String(format: "%.2f°", f.vertical))
                    LabeledContent("FOV diagonal", value: String(format: "%.2f°", f.diagonal))
                    LabeledContent("Aspect desanamorfizado", value: String(format: "%.3f:1", f.desqueezedAspect))
                    LabeledContent("Crop factor (diag.)", value: String(format: "%.2fx",
                        LensMath.cropFactor(widthMM: model.mode.widthMM, heightMM: model.mode.heightMM)))
                    LabeledContent("Focal eq. FF (horizontal)", value: String(format: "%.1f mm", model.horizontalEquivalentFF))
                    if let phoneLens {
                        let s = model.solution(for: phoneLens)
                        LabeledContent("Cámara del móvil", value: String(format: "%.1f° H base", phoneLens.horizontalFOV))
                        LabeledContent("Zoom aplicado", value: String(format: "%.2fx", s.zoomFactor))
                        if s.isOutOfRange {
                            Text("Este encuadre es más ancho que la cámara más angular del móvil. Se muestra el máximo posible y el recuadro rojo indica lo que falta. Un adaptador gran angular externo exigiría calibración.")
                                .font(.footnote).foregroundStyle(.red)
                        }
                    }
                    if model.vignettes {
                        Text("Círculo de imagen \(Int(model.lens.imageCircleMM)) mm < diagonal del formato: viñeteo probable.")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    if model.dataIsUnverified {
                        Text("Algún dato de esta combinación está marcado como no verificado en la base de datos.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("Opciones") {
                    Toggle("Copiar también a Fotos", isOn: $copyToPhotos)
                }
            }
            .navigationTitle("Configuración")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
    }
}
