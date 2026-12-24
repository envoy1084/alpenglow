import Metal
import os

/// A single producer submits commands on one queue. Each slot fences its own mutable
/// resources. Allocate one copy of each upload buffer per slot and use the supplied index.
public final class FrameQueue {
    private let queue: MTLCommandQueue
    private let slots: [DispatchSemaphore]
    private let failure = OSAllocatedUnfairLock<Error?>(initialState: nil)
    private var next = 0
    public var capacity: Int { slots.count }

    public init(device: MTLDevice, capacity: Int = 3) throws {
        precondition(capacity > 0)
        guard let queue = device.makeCommandQueue() else { throw MetalFailure.allocation("frame queue") }
        self.queue = queue
        slots = (0..<capacity).map { _ in DispatchSemaphore(value: 1) }
    }

    /// An encoding failure releases the slot immediately without presenting a partial frame.
    /// An asynchronous GPU failure is thrown on the next submission. `pause` is the least time in seconds that the
    /// frame before stays on screen.
    @discardableResult
    public func submit(
        presenting drawable: MTLDrawable? = nil, noSoonerThan pause: Double = 0,
        _ encode: (MTLCommandBuffer, Int) throws -> Void
    ) throws -> MTLCommandBuffer {
        let index = next
        let fence = slots[index]
        fence.wait()
        do {
            if let error = failure.withLock({ value in
                defer { value = nil }
                return value
            }) {
                throw error
            }
            guard let command = queue.makeCommandBuffer() else { throw MetalFailure.allocation("frame commands") }
            command.label = "Frame \(index)"
            try encode(command, index)
            if let drawable {
                if pause > 0 {
                    command.present(drawable, afterMinimumDuration: pause)
                } else {
                    command.present(drawable)
                }
            }
            command.addCompletedHandler { [failure] buffer in
                if let error = buffer.error { failure.withLock { $0 = $0 ?? error } }
                fence.signal()
            }
            command.commit()
            next = (index + 1) % capacity
            return command
        } catch {
            fence.signal()
            throw error
        }
    }
}
