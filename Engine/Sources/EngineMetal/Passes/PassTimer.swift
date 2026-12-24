import Metal

/// Times every pass of one frame at a time by the GPU's own clock. Set `current` to have passes report to it.
public final class PassTimer {
    nonisolated(unsafe) public static var current: PassTimer?

    /// Milliseconds spent on vertices or a kernel, and on fragments. Passes overlap, so the sum exceeds the frame.
    public struct Span {
        public var work = 0.0
        public var fragments = 0.0
    }

    private static let room = 256
    private let samples: MTLCounterSampleBuffer
    private let device: MTLDevice
    private var labels: [(name: String, first: Int, draws: Bool)] = []
    /// Work that takes no samples of its own, and how many passes were encoded before it.
    private var gaps: [(name: String, after: Int)] = []
    private var used = 0
    private var frames: [[String: Span]] = []
    private var order: [String] = []

    public init?(_ device: MTLDevice) {
        guard device.supportsCounterSampling(.atStageBoundary),
            let set = device.counterSets?.first(where: { $0.name == MTLCommonCounterSet.timestamp.rawValue })
        else { return nil }
        let spec = MTLCounterSampleBufferDescriptor()
        spec.counterSet = set
        spec.storageMode = .shared
        spec.sampleCount = Self.room
        guard let samples = try? device.makeCounterSampleBuffer(descriptor: spec) else { return nil }
        self.samples = samples
        self.device = device
    }

    private func claim(_ label: String, draws: Bool) -> Int? {
        let count = draws ? 4 : 2
        guard used + count <= Self.room else { return nil }
        labels.append((label, used, draws))
        used += count
        return used - count
    }

    func watch(_ pass: MTLRenderPassDescriptor, _ label: String) {
        guard let first = claim(label, draws: true), let slot = pass.sampleBufferAttachments[0] else { return }
        slot.sampleBuffer = samples
        slot.startOfVertexSampleIndex = first
        slot.endOfVertexSampleIndex = first + 1
        slot.startOfFragmentSampleIndex = first + 2
        slot.endOfFragmentSampleIndex = first + 3
    }

    func watch(_ pass: MTLComputePassDescriptor, _ label: String) {
        guard let first = claim(label, draws: false), let slot = pass.sampleBufferAttachments[0] else { return }
        slot.sampleBuffer = samples
        slot.startOfEncoderSampleIndex = first
        slot.endOfEncoderSampleIndex = first + 1
    }

    /// MetalFX encodes its own passes. Its time is what lies between the end of the passes before it and the first
    /// fragments or kernel after it.
    public func bridge(_ label: String) { gaps.append((label, labels.count)) }

    /// Call when the frame has completed, before the next is encoded. Returns its passes by name.
    @discardableResult
    public func finishFrame() -> [String: Span] {
        defer {
            labels = []
            gaps = []
            used = 0
        }
        guard used > 0, let data = try? samples.resolveCounterRange(0..<used) else { return [:] }
        let stamps = data.withUnsafeBytes { Array($0.bindMemory(to: MTLCounterResultTimestamp.self)) }
        func milliseconds(_ first: Int) -> Double {
            let (a, b) = (stamps[first].timestamp, stamps[first + 1].timestamp)
            return a == 0 || b <= a || b == MTLCounterErrorValue ? 0 : Double(b - a) / 1e6
        }
        var frame: [String: Span] = [:]
        for (name, first, draws) in labels {
            if !order.contains(name) { order.append(name) }
            frame[name, default: Span()].work += milliseconds(first)
            if draws { frame[name, default: Span()].fragments += milliseconds(first + 2) }
        }
        for (name, after) in gaps where after > 0 && after < labels.count {
            let ends = labels[..<after].map { stamps[$0.first + ($0.draws ? 3 : 1)].timestamp }
            let starts = labels[after...].map { stamps[$0.first + ($0.draws ? 2 : 0)].timestamp }
            guard let end = ends.max(), let start = starts.filter({ $0 > 0 }).min(), start > end else { continue }
            if !order.contains(name) { order.append(name) }
            frame[name, default: Span()].work += Double(start - end) / 1e6
        }
        frames.append(frame)
        return frame
    }

    /// Medians by pass, in the order they were first drawn.
    public func medians() -> [(name: String, span: Span)] {
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        return order.map { name in
            let spans = frames.map { $0[name] ?? Span() }
            return (name, Span(work: median(spans.map(\.work)), fragments: median(spans.map(\.fragments))))
        }
    }
}
