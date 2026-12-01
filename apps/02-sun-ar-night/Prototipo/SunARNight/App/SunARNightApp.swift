import CoreImage
import SwiftData
import SwiftUI
import UIKit

@main
struct SunARNightApp: App {
    @StateObject private var location = LocationProvider()
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(location)
                .environmentObject(appState)
        }
        .modelContainer(for: ScoutSpot.self)
    }
}

/// Estado compartido entre pestañas.
final class AppState: ObservableObject {
    enum Tab: Hashable { case ar, night, spots }

    @Published var selectedTab: Tab = .ar
    /// Instante a simular (por defecto, ahora).
    @Published var selectedDate = Date()
    /// Fotograma enviado desde la vista AR a la simulación nocturna.
    @Published var nightSource: UIImage?
    @Published var nightDepth: CIImage?

    func sendToNightSimulator(image: UIImage, depth: CIImage?) {
        nightDepth = depth
        nightSource = image
        selectedTab = .night
    }
}

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            SunARScreen()
                .tabItem { Label("Sol AR", systemImage: "sun.max") }
                .tag(AppState.Tab.ar)
            NightSimulatorView()
                .tabItem { Label("Noche", systemImage: "moon.stars") }
                .tag(AppState.Tab.night)
            SpotsView()
                .tabItem { Label("Localizaciones", systemImage: "mappin.and.ellipse") }
                .tag(AppState.Tab.spots)
        }
    }
}
