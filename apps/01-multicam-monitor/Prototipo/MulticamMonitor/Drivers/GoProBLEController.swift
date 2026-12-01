import Foundation
import CoreBluetooth

struct DiscoveredGoPro: Identifiable, Hashable {
    let id: UUID
    let name: String
    let rssi: Int
}

/// Control BLE de varias GoPro a la vez (Open GoPro permite BLE en paralelo; Wi-Fi solo a 1 dispositivo).
/// Solo implementa lo imprescindible: escanear, conectar y Set Shutter on/off.
/// Notas Open GoPro:
///  - Las GoPro anuncian el servicio 0xFEA6.
///  - Comandos TLV en la característica GP-0072, respuestas por notificación en GP-0073.
///  - Set Shutter: [len=0x03, cmd=0x01, paramLen=0x01, valor 0x01/0x00].
///  - La primera conexión requiere emparejar (la cámara en modo "Conectar dispositivo").
///  - TODO MVP: keep-alive (setting 91) cada ~3 s, lectura de estado (query 0x13 / registro 0x53),
///    aprovisionamiento COHN por protobuf y encendido/apagado de la Wi-Fi (0x17).
@MainActor
final class GoProBLEController: NSObject {
    static let serviceUUID = CBUUID(string: "FEA6")
    static let commandUUID = CBUUID(string: "B5F90072-AA8D-11E3-9046-0002A5D5C51B")
    static let commandResponseUUID = CBUUID(string: "B5F90073-AA8D-11E3-9046-0002A5D5C51B")

    /// Se llama (en el MainActor) cada vez que cambia la lista de GoPro descubiertas.
    var onDiscoveredChange: (([DiscoveredGoPro]) -> Void)?
    /// Se llama cuando una GoPro se desconecta.
    var onDisconnect: ((UUID) -> Void)?

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var discovered: [UUID: DiscoveredGoPro] = [:]
    private var commandCharacteristics: [UUID: CBCharacteristic] = [:]
    private var pendingConnects: [UUID: CheckedContinuation<Void, Error>] = [:]

    override init() {
        super.init()
        // queue: nil -> los callbacks llegan por la cola principal, de ahí MainActor.assumeIsolated.
        central = CBCentralManager(delegate: self, queue: nil)
    }

    var discoveredList: [DiscoveredGoPro] {
        discovered.values.sorted { $0.name < $1.name }
    }

    func isConnected(_ id: UUID) -> Bool { commandCharacteristics[id] != nil }

    func connect(_ id: UUID) async throws {
        guard let peripheral = peripherals[id] else { throw CameraDriverError.bluetooth("GoPro no encontrada") }
        if commandCharacteristics[id] != nil { return }
        if pendingConnects[id] != nil { throw CameraDriverError.bluetooth("Conexión ya en curso") }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pendingConnects[id] = continuation
            central.connect(peripheral, options: nil)
        }
    }

    func disconnect(_ id: UUID) {
        guard let peripheral = peripherals[id] else { return }
        central.cancelPeripheralConnection(peripheral)
    }

    func setShutter(_ on: Bool, for id: UUID) throws {
        guard let peripheral = peripherals[id], let characteristic = commandCharacteristics[id] else {
            throw CameraDriverError.notConnected
        }
        let payload = Data([0x03, 0x01, 0x01, on ? 0x01 : 0x00])
        peripheral.writeValue(payload, for: characteristic, type: .withResponse)
    }

    // MARK: - Privado

    private func finishConnect(_ id: UUID, error: Error?) {
        guard let continuation = pendingConnects.removeValue(forKey: id) else { return }
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }

    private func notifyDiscovered() {
        onDiscoveredChange?(discoveredList)
    }
}

// MARK: - CBCentralManagerDelegate

extension GoProBLEController: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state == .poweredOn {
                central.scanForPeripherals(withServices: [GoProBLEController.serviceUUID], options: nil)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let rssi = RSSI.intValue
        MainActor.assumeIsolated {
            let id = peripheral.identifier
            peripherals[id] = peripheral
            let name = peripheral.name ?? advertisedName ?? "GoPro"
            discovered[id] = DiscoveredGoPro(id: id, name: name, rssi: rssi)
            notifyDiscovered()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            peripheral.delegate = self
            peripheral.discoverServices([GoProBLEController.serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            finishConnect(peripheral.identifier,
                          error: error ?? CameraDriverError.bluetooth("Fallo al conectar"))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            let id = peripheral.identifier
            commandCharacteristics[id] = nil
            finishConnect(id, error: CameraDriverError.bluetooth("Desconectada"))
            onDisconnect?(id)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension GoProBLEController: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                finishConnect(peripheral.identifier, error: error)
                return
            }
            guard let service = peripheral.services?.first(where: { $0.uuid == GoProBLEController.serviceUUID }) else {
                finishConnect(peripheral.identifier, error: CameraDriverError.bluetooth("Servicio GoPro no encontrado"))
                return
            }
            peripheral.discoverCharacteristics([GoProBLEController.commandUUID,
                                                GoProBLEController.commandResponseUUID], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                finishConnect(peripheral.identifier, error: error)
                return
            }
            for characteristic in service.characteristics ?? [] {
                if characteristic.uuid == GoProBLEController.commandUUID {
                    commandCharacteristics[peripheral.identifier] = characteristic
                } else if characteristic.uuid == GoProBLEController.commandResponseUUID {
                    // Suscribirse fuerza el emparejamiento cifrado la primera vez.
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            }
            if commandCharacteristics[peripheral.identifier] != nil {
                finishConnect(peripheral.identifier, error: nil)
            } else {
                finishConnect(peripheral.identifier, error: CameraDriverError.bluetooth("Característica de comandos no encontrada"))
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        // Respuesta TLV: [len, cmdId, resultado]. resultado 0 = OK. El prototipo no la procesa.
    }
}
