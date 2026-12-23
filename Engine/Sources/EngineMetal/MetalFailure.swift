import Foundation

/// Construction and submission failures that Metal reports without an NSError.
public enum MetalFailure: LocalizedError {
    case allocation(String)
    case missingFunction(String)
    case invalidMesh(String)
    case encoding(String)

    public var errorDescription: String? {
        switch self {
        case .allocation(let name): return "Metal could not allocate \(name)."
        case .missingFunction(let name): return "The Metal library has no function named \(name)."
        case .invalidMesh(let name): return "The mesh \(name) has invalid vertex or triangle indices."
        case .encoding(let pass): return "Metal could not encode \(pass)."
        }
    }
}
