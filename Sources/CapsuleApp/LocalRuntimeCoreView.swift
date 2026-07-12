import CapsuleCore
import SwiftUI

struct LocalRuntimeCoreView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            systemCard
            LocalRuntimeResourcesView(model: model)
            LocalRuntimeActionView(model: model)
            scopeCard
        }
    }

    private var systemCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("System Service", systemImage: "switch.2")
                .font(.headline)
            Text("Start and stop are high-gate typed operations. Start always disables kernel installation and requires local vminit and kernel readiness.")
                .font(.caption)
                .foregroundStyle(.secondary)
            switch model.localRuntimeResources {
            case .idle:
                Text("Refresh to bind service truth.").foregroundStyle(.secondary)
            case .refreshing:
                ProgressView("Refreshing service and resource truth…")
            case .failed(let lastKnown, let failure):
                Label(failure.localRuntimeMessage, systemImage: "exclamationmark.shield")
                    .foregroundStyle(Theme.warning)
                if let lastKnown {
                    runtimeFact("Last-known service", lastKnown.binding.service.state.rawValue)
                    runtimeFact("Last sampled", lastKnown.attemptedAt.formatted(date: .abbreviated, time: .standard))
                }
            case .loaded(let inventory):
                runtimeFact("State", inventory.binding.service.state.rawValue)
                runtimeFact("CLI", inventory.binding.surface.version.version.description)
                runtimeFact("Binary", inventory.binding.binary.executableURL.path)
                HStack {
                    if inventory.binding.service.state == .running {
                        Button("Plan Service Stop", role: .destructive) {
                            model.prepareLocalRuntimeSystemStop()
                        }
                        .accessibilityIdentifier("local-runtime-system-stop")
                    } else if inventory.binding.service.state == .stopped
                                || inventory.binding.service.state == .unregistered {
                        Button("Plan Service Start") {
                            model.prepareLocalRuntimeSystemStart()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .accessibilityIdentifier("local-runtime-system-start")
                    }
                }
                .disabled(model.localRuntimeResourceTask != nil)
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-system-card")
    }

    private var scopeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Gate 6 Boundary", systemImage: "lock.shield")
                .font(.headline)
            Text("Registry login/logout and credential management remain Gate 7. Authenticated pull/push fail closed; Capsule does not read, import, or save existing registry secrets.")
            Text("Volumes, networks, Dashboard, Command History, Diagnostics, and macOS polish also remain Gate 7.")
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .runtimeCard(color: Theme.warning)
        .accessibilityIdentifier("local-runtime-gate7-boundary")
    }
}

func runtimeFact(_ title: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
        Text(title)
            .foregroundStyle(.secondary)
            .frame(width: 150, alignment: .leading)
        Text(value).textSelection(.enabled)
    }
    .font(.system(size: 12, design: .monospaced))
}
