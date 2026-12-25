import Foundation

/// A part of the game that loads on another core while the others go on.
final class LoadingPart<Value>: @unchecked Sendable {
    private let done = DispatchGroup()
    private var result: Result<Value, Error>?

    init(_ make: @escaping () throws -> Value) {
        done.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            self.result = Result(catching: make)
            self.done.leave()
        }
    }

    /// Waits until it is there.
    func value() throws -> Value {
        done.wait()
        return try result!.get()
    }
}
