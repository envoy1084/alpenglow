import Foundation

enum BuildError: LocalizedError {
    case resource(String)
    var errorDescription: String? {
        switch self {
        case .resource(let message): return message
        }
    }
}
