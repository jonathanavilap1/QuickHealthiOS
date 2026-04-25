import Foundation

final class APIClient {
    private let baseURL: URL

    init(baseURL: URL = AppConfig.apiBaseURL) {
        self.baseURL = baseURL
    }

    func request(
        path: String,
        method: String = "GET",
        idToken: String? = nil,
        body: Data? = nil,
        additionalHeaders: [String: String] = [:]
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let idToken {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        additionalHeaders.forEach { key, value in
            request.setValue(value, forHTTPHeaderField: key)
        }

        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.network("Respuesta invalida del servidor")
            }

            switch httpResponse.statusCode {
            case 200...299:
                return data
            case 401, 403:
                throw APIError.unauthorized
            case 404:
                let message = (try? JSONDecoder().decode(ServerErrorResponse.self, from: data).message)
                    ?? String(data: data, encoding: .utf8)
                    ?? "No se encontro el recurso solicitado"
                throw APIError.notFound(message)
            default:
                let message = (try? JSONDecoder().decode(ServerErrorResponse.self, from: data).message)
                    ?? String(data: data, encoding: .utf8)
                    ?? "Error del servidor"
                throw APIError.server(message)
            }
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.network(error.localizedDescription)
        }
    }
}

private struct ServerErrorResponse: Decodable {
    let message: String
}
