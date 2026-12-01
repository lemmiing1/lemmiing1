import SwiftUI

/// Alta manual de cámaras. Los iPhones en modo Cámara aparecen solos (Multipeer).
@MainActor
struct AddCameraView: View {
    enum Kind: String, CaseIterable, Identifiable {
        case goProHTTP = "GoPro Wi-Fi"
        case goProBLE = "GoPro BLE"
        case sony = "Sony"
        case dji = "DJI"
        case demo = "Demo"
        var id: String { rawValue }
    }

    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var kind: Kind = .goProHTTP
    @State private var name = "GoPro 1"
    @State private var host = "10.5.5.9:8080"
    @State private var useCOHN = false
    @State private var username = "gopro"
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Tipo", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch kind {
                case .goProHTTP: goProHTTPSection
                case .goProBLE: goProBLESection
                case .sony: sonySection
                case .dji: djiSection
                case .demo: demoSection
                }

                Section {
                    Text("iPhone como cámara: abre esta app en el otro iPhone, elige «Cámara» y aparecerá automáticamente en la cuadrícula.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Añadir cámara")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onChange(of: kind) { _, newKind in
                if newKind == .goProBLE { model.startGoProBLEScan() }
            }
        }
    }

    private var goProHTTPSection: some View {
        Section {
            TextField("Nombre", text: $name)
            Toggle("COHN (GoPro unida al router)", isOn: $useCOHN)
                .onChange(of: useCOHN) { _, cohn in
                    host = cohn ? "192.168.8.101" : "10.5.5.9:8080"
                }
            TextField(useCOHN ? "IP de la GoPro en el router" : "IP:puerto", text: $host)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if useCOHN {
                TextField("Usuario COHN", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Contraseña COHN", text: $password)
            }
            Button("Añadir GoPro") {
                model.addGoProHTTP(name: name, host: host, useCOHN: useCOHN,
                                   username: username, password: password)
                dismiss()
            }
        } header: {
            Text("GoPro por Wi-Fi (Open GoPro HTTP)")
        } footer: {
            Text("Modo AP: el dispositivo se une a la Wi-Fi de la GoPro (solo 1 GoPro a la vez). COHN (HERO12/13): la GoPro se une a tu router y se pueden controlar varias. El aprovisionamiento COHN (BLE) aún no está en el prototipo.")
        }
    }

    private var goProBLESection: some View {
        Section {
            if model.discoveredGoPros.isEmpty {
                HStack {
                    ProgressView()
                    Text("Buscando GoPro por Bluetooth…")
                }
            }
            ForEach(model.discoveredGoPros) { gopro in
                Button {
                    model.addGoProBLE(gopro)
                    dismiss()
                } label: {
                    HStack {
                        Text(gopro.name)
                        Spacer()
                        Text("\(gopro.rssi) dBm").foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("GoPro por Bluetooth (solo REC)")
        } footer: {
            Text("BLE permite controlar varias GoPro a la vez sin Wi-Fi, pero sin live view. La primera vez, pon la GoPro en modo «Conectar dispositivo».")
        }
    }

    private var sonySection: some View {
        Section {
            TextField("Nombre", text: $name)
            TextField("IP de la cámara", text: $host)
                .keyboardType(.numbersAndPunctuation)
            Button("Añadir (stub)") {
                model.addSony(name: name, host: host)
                dismiss()
            }
        } header: {
            Text("Sony (PTP/IP)")
        } footer: {
            Text("Pendiente: implementar Sony Camera Remote Command sobre PTP/IP. El tile mostrará «No implementado».")
        }
    }

    private var djiSection: some View {
        Section {
            TextField("Nombre", text: $name)
            Button("Añadir (stub)") {
                model.addDJI(name: name)
                dismiss()
            }
        } header: {
            Text("DJI Osmo")
        } footer: {
            Text("Sin SDK público para Osmo. Fase 2: REC por BLE con el protocolo del demo oficial de DJI (Osmo Action 4/5 Pro/6, Osmo 360). Sin live view.")
        }
    }

    private var demoSection: some View {
        Section {
            Button("Añadir 4 cámaras demo") {
                model.addMockCameras()
                dismiss()
            }
        } footer: {
            Text("Cámaras simuladas para probar la interfaz sin hardware (funciona en el simulador).")
        }
    }
}

/// Ajustes rápidos de ISO y balance de blancos de una cámara.
@MainActor
struct CameraSettingsSheet: View {
    let tile: CameraTile
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    private let isoValues = [100, 200, 400, 800, 1600, 3200, 6400, 12800]
    private let kelvinValues = [2800, 3200, 4300, 5600, 6500]

    private var isoText: String {
        if let iso = tile.status.iso { return "\(iso)" }
        return "—"
    }

    private var wbText: String {
        if let kelvin = tile.status.whiteBalanceKelvin { return "\(kelvin)K" }
        return "—"
    }

    var body: some View {
        NavigationStack {
            Form {
                if !tile.driver.capabilities.iso && !tile.driver.capabilities.whiteBalance {
                    Text("Esta cámara no permite cambiar ISO/WB desde la app todavía.")
                        .foregroundStyle(.secondary)
                }
                if tile.driver.capabilities.iso {
                    Section("ISO (actual: \(isoText))") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))]) {
                            ForEach(isoValues, id: \.self) { iso in
                                Button("\(iso)") {
                                    Task { await model.apply(.iso(iso), to: tile) }
                                }
                                .buttonStyle(.bordered)
                                .tint(tile.status.iso == iso ? Color.accentColor : Color.gray)
                            }
                        }
                    }
                }
                if tile.driver.capabilities.whiteBalance {
                    Section("Balance de blancos (actual: \(wbText))") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))]) {
                            ForEach(kelvinValues, id: \.self) { kelvin in
                                Button("\(kelvin)K") {
                                    Task { await model.apply(.whiteBalance(kelvin: kelvin), to: tile) }
                                }
                                .buttonStyle(.bordered)
                                .tint(tile.status.whiteBalanceKelvin == kelvin ? Color.accentColor : Color.gray)
                            }
                        }
                    }
                }
            }
            .navigationTitle(tile.driver.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
        }
    }
}
