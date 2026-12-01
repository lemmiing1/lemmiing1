import Photos

/// Copia OPCIONAL a Fotos (permiso "solo añadir"). Nunca es la copia principal:
/// la fuente de verdad es ShotStore en Application Support.
enum PhotoLibrarySaver {
    static func save(jpeg: Data) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: jpeg, options: nil)
            }
            return true
        } catch {
            return false
        }
    }
}
