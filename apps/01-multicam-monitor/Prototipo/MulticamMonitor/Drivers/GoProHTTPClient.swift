import Foundation

/// Cliente HTTP mínimo para la API Open GoPro.
/// - Modo AP de la cámara:  http://10.5.5.9:8080  (el iPhone/iPad se une a la Wi-Fi de la GoPro; 1 cámara a la vez).
/// - Modo COHN (HERO12/13): https://<ip-en-tu-router>  con Basic Auth (usuario/contraseña del estado COHN).
/// Es un actor para serializar el acceso y poder compartirlo entre tareas sin carreras.
actor GoProHTTPClient {
    let baseURL: URL
    private let session: URLSession
    private let authorizationHeader: String?

    init(baseURL: URL, username: String? = nil, password: String? = nil) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config,
                                  delegate: LocalNetworkTrustDelegate(),
                                  delegateQueue: nil)
        if let username, let password, !username.isEmpty {
            let token = Data("\(username):\(password)".utf8).base64EncodedString()
            self.authorizationHeader = "Basic \(token)"
        } else {
            self.authorizationHeader = nil
        }
    }

    /// GET a un endpoint Open GoPro (p. ej. "/gopro/camera/state").
    func get(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path),
                                             resolvingAgainstBaseURL: false) else {
            throw CameraDriverError.invalidAddress
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw CameraDriverError.invalidAddress }

        var request = URLRequest(url: url)
        if let authorizationHeader {
            request.setValue(authorizationHeader, forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CameraDriverError.http(statusCode: -1) }
        guard (200..<300).contains(http.statusCode) else { throw CameraDriverError.http(statusCode: http.statusCode) }
        return data
    }
}

/// COHN usa un certificado autofirmado por la propia GoPro.
/// PROTOTIPO: acepta cualquier certificado de servidor. En producción hay que fijar (pin)
/// la CA raíz que devuelve la cámara al aprovisionar COHN.
final class LocalNetworkTrustDelegate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
