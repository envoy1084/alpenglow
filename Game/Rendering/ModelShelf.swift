import Dispatch
import Foundation

/// Close-up models, held only while the eye is near them. They are read ahead of need, off the main thread.
final class ModelShelf {
    private enum Slot {
        case reading
        case ready(Model)
        case failed(Error)
    }

    private let models: ModelRenderer
    private let reading = DispatchQueue(label: "models", qos: .userInitiated)
    private let lock = NSLock()
    private var arrived: [(name: String, slot: Slot)] = []
    private var slots: [String: Slot] = [:]

    init(_ models: ModelRenderer) {
        self.models = models
    }

    /// The model if it is at hand. Otherwise it is on its way, or read at once when `waiting`.
    func model(_ name: String, waiting: Bool, distant: Bool = false, source: String? = nil) throws -> Model? {
        switch slots[name] {
        case .ready(let model): return model
        case .failed(let error): throw error
        case .reading where !waiting: return nil
        default: break
        }
        guard !waiting else {
            let model = try models.load(source ?? name, distant: distant)
            slots[name] = .ready(model)
            return model
        }
        slots[name] = .reading
        reading.async { [self] in
            let slot: Slot
            do { slot = .ready(try models.load(source ?? name, distant: distant)) } catch { slot = .failed(error) }
            lock.withLock { arrived.append((name, slot)) }
        }
        return nil
    }

    /// Take in what has been read since the last frame, and let go of everything not in `wanted`.
    func turn(keeping wanted: Set<String>) {
        let fresh = lock.withLock {
            defer { arrived = [] }
            return arrived
        }
        for (name, slot) in fresh {
            guard case .reading? = slots[name] else { continue }
            slots[name] = slot
        }
        slots = slots.filter { name, slot in
            if case .reading = slot { return true }
            return wanted.contains(name)
        }
    }
}
