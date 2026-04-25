import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case network(String)
    case unauthorized
    case notFound(String)
    case server(String)
    case decoding
    case validation(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "La URL de la API no es valida."
        case .network(let message):
            return message
        case .unauthorized:
            return "Tu sesion expiro. Inicia sesion de nuevo."
        case .notFound(let message):
            return message
        case .server(let message):
            return message
        case .decoding:
            return "No se pudo procesar la respuesta del servidor."
        case .validation(let message):
            return message
        }
    }
}
