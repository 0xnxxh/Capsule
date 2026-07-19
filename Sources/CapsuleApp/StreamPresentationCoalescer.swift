import CapsuleCore
import Foundation

struct LocalRuntimeStreamBatch: Equatable {
    var output = ""
    var truncatedStreams: Set<LocalProcessOutputStream> = []

    var isEmpty: Bool {
        output.isEmpty && truncatedStreams.isEmpty
    }
}

@MainActor
final class StreamPresentationCoalescer {
    static let cadenceMilliseconds = 75

    private var pending = LocalRuntimeStreamBatch()
    private var flushTask: Task<Void, Never>?
    private let publish: @MainActor (LocalRuntimeStreamBatch) -> Void

    init(publish: @escaping @MainActor (LocalRuntimeStreamBatch) -> Void) {
        self.publish = publish
    }

    func append(_ event: LocalProcessStreamEvent) {
        switch event {
        case .chunk(let chunk):
            pending.output += String(decoding: chunk.bytes, as: UTF8.self)
        case .truncated(let value):
            pending.truncatedStreams.insert(value.stream)
        }
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(
                for: .milliseconds(Self.cadenceMilliseconds)
            )
            guard !Task.isCancelled else { return }
            self?.flushNow()
        }
    }

    func flushNow() {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty else { return }
        let batch = pending
        pending = LocalRuntimeStreamBatch()
        publish(batch)
    }

    func cancel() {
        flushTask?.cancel()
        flushTask = nil
        pending = LocalRuntimeStreamBatch()
    }
}
