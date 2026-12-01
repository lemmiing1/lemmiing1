import CoreLocation
import Foundation

/// Posición GPS + precisión de la brújula (CLHeading.headingAccuracy, en grados; <0 = no válida).
final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?
    @Published private(set) var headingAccuracy: Double = -1
    @Published private(set) var trueHeading: Double?
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters // ±100 m sobra para el sol
        manager.headingFilter = 1
    }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    // MARK: CLLocationManagerDelegate (se llama en el hilo principal: el manager se crea en main)

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if authorization == .authorizedWhenInUse || authorization == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        // Evita recalcular todo por cambios de pocos metros
        if let current = location, current.distance(from: last) < 50 { return }
        location = last
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        headingAccuracy = newHeading.headingAccuracy
        trueHeading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Prototipo: se mantiene la última posición conocida (o Madrid por defecto).
    }

    func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool {
        headingAccuracy < 0 || headingAccuracy > 15
    }
}
