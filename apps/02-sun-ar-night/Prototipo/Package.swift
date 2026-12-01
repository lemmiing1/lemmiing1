// swift-tools-version:5.9
// Solo para probar SolarEngine (Foundation puro) sin simulador:  swift test  (macOS o Linux).
// La app completa se genera con XcodeGen (project.yml).
import PackageDescription

let package = Package(
    name: "SunARNight",
    platforms: [.iOS(.v17), .macOS(.v13)],
    targets: [
        // Mismo nombre de módulo que la app, para que los tests usen `@testable import SunARNight` en ambos casos.
        .target(name: "SunARNight", path: "SunARNight/Solar"),
        .testTarget(name: "SunARNightTests", dependencies: ["SunARNight"], path: "SunARNightTests"),
    ]
)
