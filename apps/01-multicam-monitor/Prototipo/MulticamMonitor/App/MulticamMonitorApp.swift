import SwiftUI

@main
struct MulticamMonitorApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
    }
}

/// Cada dispositivo elige su rol: MONITOR (iPad/iPhone en la cabina) o CÁMARA (iPhone en trípode).
enum DeviceRole: String {
    case monitor, camera
}

struct RootView: View {
    @AppStorage("deviceRole") private var roleRaw: String = ""

    var body: some View {
        switch DeviceRole(rawValue: roleRaw) {
        case .monitor:
            MonitorGridView(onExit: { roleRaw = "" })
        case .camera:
            CameraNodeView(onExit: { roleRaw = "" })
        case nil:
            RoleSelectionView(roleRaw: $roleRaw)
        }
    }
}

struct RoleSelectionView: View {
    @Binding var roleRaw: String

    var body: some View {
        VStack(spacing: 24) {
            Text("Multicam Monitor")
                .font(.largeTitle.bold())
            Text("Elige el papel de este dispositivo")
                .foregroundStyle(.secondary)

            Button {
                roleRaw = DeviceRole.monitor.rawValue
            } label: {
                Label("Monitor (cabina)", systemImage: "rectangle.split.2x2")
                    .frame(maxWidth: 320)
                    .padding()
            }
            .buttonStyle(.borderedProminent)

            Button {
                roleRaw = DeviceRole.camera.rawValue
            } label: {
                Label("Cámara (este iPhone)", systemImage: "camera")
                    .frame(maxWidth: 320)
                    .padding()
            }
            .buttonStyle(.bordered)

            Text("Monitor y cámaras deben estar en la misma Wi-Fi (router de viaje) o cerca entre sí.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .padding()
    }
}
