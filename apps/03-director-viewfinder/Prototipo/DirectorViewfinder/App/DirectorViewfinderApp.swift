import SwiftUI

@main
@MainActor
struct DirectorViewfinderApp: App {
    @StateObject private var store = ShotStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

/// Carga la base de datos de cámaras/ópticas y muestra el visor.
@MainActor
struct RootView: View {
    @State private var database: CameraDatabase?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let database {
                ViewfinderScreen(database: database)
            } else if let loadError {
                Text("No se pudo cargar database.json: \(loadError)").padding()
            } else {
                ProgressView()
            }
        }
        .task {
            do {
                database = try CameraDatabase.load()
            } catch {
                loadError = String(describing: error)
            }
        }
    }
}
