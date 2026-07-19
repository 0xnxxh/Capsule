import Foundation
import OSLog

struct PerformanceDiagnosticsConfiguration: Equatable {
    let isEnabled: Bool

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        isEnabled = environment["CAPSULE_PERF_DIAGNOSTICS"] == "1"
    }
}

enum PerformanceDiagnosticSurface: String {
    case workspace
    case remoteCommand
    case remoteDocker
    case localRuntime
}

enum PerformanceDiagnosticInteraction: String {
    case workspaceNavigation
    case localRuntimeRefresh
    case remoteDockerRefresh
    case remoteDockerPlanPreparation
    case remoteDockerExecution
}

@MainActor
enum CapsulePerformanceDiagnostics {
    private static let logger = Logger(
        subsystem: "com.capsule.app",
        category: "interaction-performance"
    )
    private static let configuration = PerformanceDiagnosticsConfiguration()
    private static var interactionStarts: [PerformanceDiagnosticInteraction: ContinuousClock.Instant] = [:]

    static func body(_ surface: PerformanceDiagnosticSurface) {
        guard configuration.isEnabled else { return }
        logger.notice("body surface=\(surface.rawValue, privacy: .public)")
    }

    static func interaction(_ interaction: PerformanceDiagnosticInteraction) {
        guard configuration.isEnabled else { return }
        interactionStarts[interaction] = .now
        logger.notice("interaction name=\(interaction.rawValue, privacy: .public)")
    }

    static func feedback(_ interaction: PerformanceDiagnosticInteraction) {
        guard configuration.isEnabled,
              let start = interactionStarts.removeValue(forKey: interaction) else {
            return
        }
        feedback(interaction, milliseconds: milliseconds(since: start))
    }

    static func feedback(
        _ interaction: PerformanceDiagnosticInteraction,
        milliseconds: Double
    ) {
        guard configuration.isEnabled else { return }
        interactionStarts.removeValue(forKey: interaction)
        logger.notice(
            "feedback name=\(interaction.rawValue, privacy: .public) latencyMs=\(milliseconds, privacy: .public)"
        )
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let components = start.duration(to: .now).components
        return Double(components.seconds) * 1_000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }
}

struct InteractionLatencySummary: Equatable {
    let sampleCount: Int
    let p50Milliseconds: Double
    let p95Milliseconds: Double

    init(milliseconds: [Double]) {
        let sorted = milliseconds.sorted()
        sampleCount = sorted.count
        p50Milliseconds = Self.percentile(0.50, values: sorted)
        p95Milliseconds = Self.percentile(0.95, values: sorted)
    }

    private static func percentile(_ value: Double, values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let rank = max(1, Int(ceil(value * Double(values.count))))
        return values[min(rank - 1, values.count - 1)]
    }
}
