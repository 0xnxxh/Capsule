import CapsuleCore
import SwiftUI

struct LocalRuntimeCoreView: View {
    @Bindable var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let section: LocalRuntimeSection

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
            if section == .system {
                systemPanel
                boundaryPanel
            }
        }
    }

    private var systemPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                CapsuleSectionHeader(
                    title: copy("runtime.system.title"),
                    detail: copy("runtime.system.detail")
                )
                switch model.localRuntimeResources {
                case .idle:
                    Text(copy("runtime.system.refreshRequired"))
                        .foregroundStyle(theme.palette.secondaryText.color)
                case .refreshing(let previous):
                    if let previous {
                        systemTruth(previous, isRefreshing: true)
                    } else {
                        ProgressView(copy("runtime.system.refreshing"))
                    }
                case .failed(let lastKnown, let failure):
                    FailurePanel(
                        category: copy("runtime.failure.title"),
                        summary: failure.localizedMessage(locale: locale),
                        evidence: lastKnown.map { $0.binding.service.state.rawValue },
                        recovery: copy("runtime.failure.recovery"),
                        retry: { Task { await model.refreshLocalRuntime() } }
                    )
                case .loaded(let inventory):
                    systemTruth(inventory, isRefreshing: false)
                }
            }
        }
        .accessibilityIdentifier("local-runtime-system-card")
    }

    @ViewBuilder
    private func systemTruth(
        _ inventory: LocalRuntimeResourceInventory,
        isRefreshing: Bool
    ) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            StatusPill(
                text: inventory.binding.service.state.rawValue,
                kind: inventory.binding.service.state == .running ? .healthy : .warning
            )
            Text(copy("runtime.system.boundTruth"))
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.secondaryText.color)
            if isRefreshing {
                Spacer()
                ProgressView().controlSize(.small)
                Text(copy("runtime.system.refreshing"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        }
        RuntimeFactRow(title: copy("runtime.fact.service"), value: inventory.binding.service.state.rawValue)
        RuntimeFactRow(title: copy("runtime.fact.cli"), value: inventory.binding.surface.version.version.description)
        RuntimeFactRow(title: copy("runtime.fact.binary"), value: inventory.binding.binary.executableURL.path)
        HStack {
            if inventory.binding.service.state == .running {
                Button(copy("runtime.action.serviceStop")) {
                    model.prepareLocalRuntimeSystemStop()
                }
                .buttonStyle(.capsuleDanger)
                .accessibilityIdentifier("local-runtime-system-stop")
            } else if inventory.binding.service.state == .stopped
                        || inventory.binding.service.state == .unregistered {
                Button(copy("runtime.action.serviceStart")) {
                    model.prepareLocalRuntimeSystemStart()
                }
                .buttonStyle(.capsulePrimary)
                .accessibilityIdentifier("local-runtime-system-start")
            }
        }
        .disabled(isRefreshing || model.localRuntimeResourceTask != nil)
    }

    private var boundaryPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Label(copy("runtime.system.boundary.title"), systemImage: "lock.shield")
                    .font(CapsuleTypography.sectionTitle)
                    .foregroundStyle(theme.palette.warning.color)
                Text(copy("runtime.system.boundary.secret"))
                Text(copy("runtime.system.boundary.scope"))
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
            .font(CapsuleTypography.caption)
        }
        .accessibilityIdentifier("local-runtime-gate7-boundary")
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
