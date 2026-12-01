import UIKit

/// Backend "IA premium" (STUB). La app NUNCA lleva claves de proveedores: habla con un backend propio
/// (proxy) que valida créditos/suscripción (App Store Server API) y llama al proveedor.
///
/// Contrato app → backend propio (propuesto):
///   POST {endpoint}/v1/night-sim
///   Authorization: Bearer <token de sesión de la app (Sign in with Apple / App Attest)>
///   Content-Type: application/json
///   { "provider": "flux-kontext-pro", "prompt": "...", "image_jpeg_base64": "...", "seed": 42 }
///   → 200 { "image_jpeg_base64": "...", "credits_left": 17 }
///
/// Backend → proveedor (ejemplos, documentación pública de cada API, verificar antes de implementar):
///   • fal.ai FLUX.1 Kontext [pro] (~0,04 $/img):
///       POST https://fal.run/fal-ai/flux-pro/kontext
///       Authorization: Key $FAL_KEY
///       { "prompt": "<prompt>", "image_url": "<URL firmada o data URI>" }
///   • Google Gemini 2.5 Flash Image "Nano Banana" (~0,039 $/img):
///       POST https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-image:generateContent
///       x-goog-api-key: $GEMINI_API_KEY
///       { "contents": [{ "parts": [ { "text": "<prompt>" },
///                                   { "inline_data": { "mime_type": "image/jpeg", "data": "<base64>" } } ] }] }
///   • OpenAI Images edits (gpt-image-*): POST https://api.openai.com/v1/images/edits (multipart: image, prompt)
final class CloudNightSimulator: NightSimulator {
    struct Configuration {
        var endpoint: URL
        var sessionToken: String
        var provider: Provider = .fluxKontextPro
    }

    enum Provider: String, Codable {
        case fluxKontextPro = "flux-kontext-pro"
        case geminiFlashImage = "gemini-2.5-flash-image"
        case openAIImage = "gpt-image"
    }

    let displayName = "IA premium (nube)"
    let isOnDevice = false
    var estimatedCostPerImageUSD: Double {
        switch configuration?.provider ?? .fluxKontextPro {
        case .fluxKontextPro: return 0.04
        case .geminiFlashImage: return 0.039
        case .openAIImage: return 0.05 // depende de calidad/tamaño y tokens de entrada
        }
    }

    let configuration: Configuration?

    init(configuration: Configuration?) {
        self.configuration = configuration
    }

    /// Prompt en inglés (los modelos rinden mejor). Insistir en conservar geometría y encuadre.
    static func prompt(for look: NightLook) -> String {
        var p = "Turn this exact photo into a realistic night scene lit by moonlight. "
            + "Keep the identical framing, camera position, perspective, geometry and every object. "
            + "Do not add or remove objects. Dark blue night sky"
        p += look.addStars ? " with visible stars. " : ". "
        p += "Switch on existing practical lights (windows, street lamps, car lights) with warm tungsten glow. "
            + "Cinematic, natural film grain, no illustration style."
        return p
    }

    func makeRequest(for input: NightInput, look: NightLook) throws -> URLRequest {
        guard let configuration else { throw NightSimulatorError.notConfigured }
        guard let jpeg = input.image.normalized(maxDimension: 1536).jpegData(compressionQuality: 0.85) else {
            throw NightSimulatorError.invalidInput
        }
        var request = URLRequest(url: configuration.endpoint.appendingPathComponent("v1/night-sim"))
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("Bearer \(configuration.sessionToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "provider": configuration.provider.rawValue,
            "prompt": Self.prompt(for: look),
            "image_jpeg_base64": jpeg.base64EncodedString(),
            "seed": 42,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func simulateNight(_ input: NightInput, look: NightLook) async throws -> UIImage {
        let request = try makeRequest(for: input, look: look)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw NightSimulatorError.server("sin respuesta") }
        guard http.statusCode == 200 else { throw NightSimulatorError.server("HTTP \(http.statusCode)") }
        struct Reply: Decodable { let image_jpeg_base64: String }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard let imageData = Data(base64Encoded: reply.image_jpeg_base64),
              let image = UIImage(data: imageData) else { throw NightSimulatorError.renderFailed }
        return image
    }
}
