import CapsuleCore
import SwiftUI

struct LocalRuntimeManagedResourcesView: View {
    @Bindable var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let section: LocalRuntimeSection
    let layout: LocalRuntimeWorkbenchLayout
    @Binding var selection: LocalRuntimeResourceSelection?
    @Binding var query: String
    @Binding var mutationDraft: LocalRuntimeMutationDraft?

    var body: some View {
        Group {
            if let inventory {
                workspace(inventory)
            } else {
                SurfacePanel {
                    CapsuleEmptyState(
                        symbol: section.symbol,
                        title: copy("runtime.empty.refresh.title"),
                        detail: copy("runtime.empty.refresh.detail"),
                        actionTitle: nil,
                        action: nil
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onChange(of: section) { _, _ in selection = nil }
        .onChange(of: query) { _, _ in keepSelectionVisible() }
        .onExitCommand { selection = nil }
    }

    private func workspace(_ inventory: LocalRuntimeResourceInventory) -> some View {
        let workspace = VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
            if model.localRuntimeResources.isRefreshing {
                refreshBanner(inventory)
            }
            statusBanner(inventory)
            table(inventory)
            if section == .registries { presets }
        }
        .accessibilityIdentifier("local-runtime-resource-table")
        return ZStack {
            if layout == .overlayInspector && selection != nil {
                workspace
                    .accessibilityElement(children: .ignore)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            } else {
                HStack(spacing: 0) {
                    workspace
                    if layout == .splitInspector, selection != nil {
                        inspector(inventory)
                            .frame(width: 340)
                            .accessibilityIdentifier("local-runtime-resource-inspector")
                    }
                }
            }
            if layout == .overlayInspector, selection != nil {
                HStack(spacing: 0) {
                    theme.palette.appBackground.color.opacity(0.72)
                        .contentShape(Rectangle())
                        .onTapGesture { selection = nil }
                    inspector(inventory)
                        .frame(width: 340)
                        .shadow(radius: 16)
                        .accessibilityIdentifier("local-runtime-resource-inspector")
                }
            }
        }
    }

    private func refreshBanner(_ inventory: LocalRuntimeResourceInventory) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            HStack(spacing: CapsuleSpacing.sm) {
                ProgressView().controlSize(.small)
                Text(copy("runtime.loading.resources"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Spacer()
                Text(inventory.attemptedAt.formatted(date: .abbreviated, time: .standard))
                    .font(CapsuleTypography.metadata.monospaced())
                    .foregroundStyle(theme.palette.tertiaryText.color)
            }
        }
        .accessibilityIdentifier("local-runtime-managed-resource-refreshing")
    }

    @ViewBuilder
    private func table(_ inventory: LocalRuntimeResourceInventory) -> some View {
        switch section {
        case .volumes:
            let rows = volumes(inventory.volumes)
                .filter { matches($0.id.rawValue, $0.driver, $0.format) }
                .map(LocalVolumeRow.init)
            if rows.isEmpty { tableEmpty() }
            else {
                CapsuleDataTable(
                    rows: rows,
                    selection: selectionBinding,
                    minimumWidth: 680,
                    axes: [.horizontal, .vertical]
                ) {
                    volumeColumns
                } rowContent: { row in
                    volumeColumns(row)
                }
                .accessibilityIdentifier("local-runtime-volumes-card")
            }
        case .networks:
            let rows = networks(inventory.networks)
                .filter { matches($0.id.rawValue, $0.mode, $0.plugin) }
                .map(LocalNetworkRow.init)
            if rows.isEmpty { tableEmpty() }
            else {
                CapsuleDataTable(
                    rows: rows,
                    selection: selectionBinding,
                    minimumWidth: 720,
                    axes: [.horizontal, .vertical]
                ) {
                    networkColumns
                } rowContent: { row in
                    networkColumns(row)
                }
                .accessibilityIdentifier("local-runtime-networks-card")
            }
        case .registries:
            let rows = registries(inventory.registries)
                .filter { matches($0.endpoint.rawValue, $0.account.rawValue) }
                .map(LocalRegistryRow.init)
            if rows.isEmpty { tableEmpty() }
            else {
                CapsuleDataTable(
                    rows: rows,
                    selection: selectionBinding,
                    minimumWidth: 640,
                    axes: [.horizontal, .vertical]
                ) {
                    registryColumns
                } rowContent: { row in
                    registryColumns(row)
                }
                .accessibilityIdentifier("local-runtime-registries-card")
            }
        default:
            EmptyView()
        }
    }

    private var volumeColumns: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableHeaderCell(text: copy("runtime.table.name"), width: 190)
            CapsuleTableHeaderCell(text: copy("runtime.table.driver"), width: 120)
            CapsuleTableHeaderCell(text: copy("runtime.table.format"), width: 100)
            CapsuleTableHeaderCell(text: copy("runtime.table.size"), width: 130)
            CapsuleTableHeaderCell(text: copy("runtime.table.kind"), width: 110)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
    }

    private func volumeColumns(_ row: LocalVolumeRow) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableValueCell(
                text: row.summary.id.rawValue,
                width: 190,
                monospaced: true
            )
            CapsuleTableValueCell(text: row.summary.driver, width: 120)
            CapsuleTableValueCell(text: row.summary.format, width: 100)
            CapsuleTableValueCell(text: format(row.summary.sizeBytes), width: 130)
            CapsuleTableValueCell(
                text: copy(row.summary.isAnonymous ? "runtime.value.anonymous" : "runtime.value.named"),
                width: 110
            )
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .accessibilityIdentifier("local-runtime-volume-\(row.summary.id.rawValue)")
    }

    private var networkColumns: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableHeaderCell(text: copy("runtime.table.name"), width: 180)
            CapsuleTableHeaderCell(text: copy("runtime.table.mode"), width: 120)
            CapsuleTableHeaderCell(text: copy("runtime.table.plugin"), width: 120)
            CapsuleTableHeaderCell(text: copy("runtime.table.ipv4"), width: 160)
            CapsuleTableHeaderCell(text: copy("runtime.table.kind"), width: 100)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
    }

    private func networkColumns(_ row: LocalNetworkRow) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableValueCell(
                text: row.summary.id.rawValue,
                width: 180,
                monospaced: true
            )
            CapsuleTableValueCell(text: row.summary.mode, width: 120)
            CapsuleTableValueCell(text: row.summary.plugin, width: 120)
            CapsuleTableValueCell(
                text: row.summary.ipv4Subnet ?? copy("common.none"),
                width: 160,
                monospaced: true
            )
            CapsuleTableValueCell(
                text: copy(row.summary.isBuiltin ? "runtime.value.builtin" : "runtime.value.custom"),
                width: 100
            )
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .accessibilityIdentifier("local-runtime-network-\(row.summary.id.rawValue)")
    }

    private var registryColumns: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableHeaderCell(text: copy("runtime.table.endpoint"), width: 230)
            CapsuleTableHeaderCell(text: copy("runtime.table.account"), width: 180)
            CapsuleTableHeaderCell(text: copy("runtime.table.modified"), width: 180)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
    }

    private func registryColumns(_ row: LocalRegistryRow) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableValueCell(
                text: row.summary.endpoint.rawValue,
                width: 230,
                monospaced: true
            )
            CapsuleTableValueCell(text: row.summary.account.rawValue, width: 180)
            CapsuleTableValueCell(
                text: row.summary.modifiedAt.formatted(date: .abbreviated, time: .shortened),
                width: 180
            )
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .accessibilityIdentifier("local-runtime-registry-\(row.summary.endpoint.rawValue)")
    }

    @ViewBuilder
    private func inspector(_ inventory: LocalRuntimeResourceInventory) -> some View {
        switch selection {
        case .volume(let id):
            if let item = volumes(inventory.volumes).first(where: { $0.id == id }) {
                ResourceInspector(
                    title: copy("runtime.inspector.volume"),
                    identity: item.id.rawValue
                ) {
                    RuntimeFactList(facts: [
                        (copy("runtime.table.driver"), item.driver),
                        (copy("runtime.table.format"), item.format),
                        (copy("runtime.table.size"), format(item.sizeBytes)),
                        (copy("runtime.table.kind"), copy(item.isAnonymous ? "runtime.value.anonymous" : "runtime.value.named"))
                    ])
                    detailPresentation
                } actions: {
                    Button(copy("common.delete")) {
                        model.prepareLocalRuntimeVolumeDelete(item)
                    }
                    .buttonStyle(.capsuleDanger)
                }
                .task { model.selectLocalRuntimeVolume(item) }
            }
        case .network(let id):
            if let item = networks(inventory.networks).first(where: { $0.id == id }) {
                ResourceInspector(
                    title: copy("runtime.inspector.network"),
                    identity: item.id.rawValue
                ) {
                    RuntimeFactList(facts: [
                        (copy("runtime.table.mode"), item.mode),
                        (copy("runtime.table.plugin"), item.plugin),
                        (copy("runtime.table.ipv4"), item.ipv4Subnet ?? copy("common.none")),
                        (copy("runtime.table.ipv6"), item.ipv6Subnet ?? copy("common.none")),
                        (copy("runtime.table.kind"), copy(item.isBuiltin ? "runtime.value.builtin" : "runtime.value.custom"))
                    ])
                    detailPresentation
                } actions: {
                    Button(copy("common.delete")) {
                        model.prepareLocalRuntimeNetworkDelete(item)
                    }
                    .buttonStyle(.capsuleDanger)
                    .disabled(item.isBuiltin)
                }
                .task { model.selectLocalRuntimeNetwork(item) }
            }
        case .registry(let endpoint):
            if let item = registries(inventory.registries).first(where: { $0.endpoint == endpoint }) {
                ResourceInspector(
                    title: copy("runtime.inspector.registry"),
                    identity: item.endpoint.rawValue
                ) {
                    RuntimeFactList(facts: [
                        (copy("runtime.table.account"), item.account.rawValue),
                        (copy("runtime.table.modified"), item.modifiedAt.formatted(date: .abbreviated, time: .standard)),
                        (copy("runtime.fact.secretOwner"), copy("runtime.registry.secretOwner.value"))
                    ])
                    Text(copy("runtime.registry.secretBoundary"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                } actions: {
                    Button(copy("runtime.action.logout")) {
                        model.prepareLocalRuntimeRegistryLogout(item)
                    }
                    .buttonStyle(.capsuleDanger)
                }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var detailPresentation: some View {
        switch model.localRuntimeDetail {
        case .loading:
            ProgressView(copy("runtime.loading.detail"))
        case .failed(let failure):
            Text(failure.localizedMessage(locale: locale))
                .foregroundStyle(theme.palette.warning.color)
        case .volume(let detail):
            RuntimeFactList(facts: [(copy("runtime.fact.source"), detail.source)])
            HStack {
                Button(copy("runtime.action.revealFinder")) {
                    model.revealLocalRuntimePathInFinder(detail.source)
                }
                .buttonStyle(.capsuleSecondary)
                Button(copy("runtime.action.openTerminal")) {
                    model.openLocalRuntimePathInTerminal(detail.source)
                }
                .buttonStyle(.capsuleSecondary)
            }
        case .network(let detail):
            RuntimeFactList(facts: [
                (copy("runtime.fact.gateway"), detail.ipv4Gateway ?? copy("common.none"))
            ])
        case .idle, .container, .image:
            EmptyView()
        }
    }

    private var presets: some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                CapsuleSectionHeader(
                    title: copy("runtime.presets.title"),
                    detail: copy("runtime.presets.detail")
                )
                if model.document.localRuntimePresets.isEmpty {
                    Text(copy("runtime.presets.empty"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                } else {
                    ForEach(model.document.localRuntimePresets) { preset in
                        HStack {
                            Text(preset.name).font(CapsuleTypography.label)
                            Spacer()
                            Button(copy("runtime.action.prepare")) {
                                model.prepareLocalRuntimePreset(preset)
                            }
                            .buttonStyle(.capsuleSecondary)
                            Button(copy("common.delete")) {
                                Task { await model.deleteLocalRuntimePreset(id: preset.id) }
                            }
                            .buttonStyle(.capsuleDanger)
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("local-runtime-presets-card")
    }

    private func statusBanner(_ inventory: LocalRuntimeResourceInventory) -> some View {
        let availability: LocalRuntimeResourceAvailability = switch section {
        case .volumes: inventory.volumes.availability
        case .networks: inventory.networks.availability
        case .registries: inventory.registries.availability
        default: .unknown
        }
        return SurfacePanel(padding: CapsuleSpacing.sm) {
            HStack(spacing: CapsuleSpacing.sm) {
                StatusPill(
                    text: availability.localizedTitle(locale: locale),
                    kind: availability.statusKind
                )
                Text(availability.localizedMessage(locale: locale))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Spacer()
                Text(inventory.attemptedAt.formatted(date: .abbreviated, time: .standard))
                    .font(CapsuleTypography.metadata.monospaced())
            }
        }
    }

    private func tableEmpty() -> some View {
        SurfacePanel {
            CapsuleEmptyState(
                symbol: query.isEmpty ? section.symbol : "line.3.horizontal.decrease.circle",
                title: copy(query.isEmpty ? "runtime.empty.resource.title" : "runtime.empty.filter.title"),
                detail: copy(query.isEmpty ? "runtime.empty.resource.detail" : "runtime.empty.filter.detail"),
                actionTitle: query.isEmpty ? nil : copy("runtime.search.clear"),
                action: query.isEmpty ? nil : { query = "" }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var inventory: LocalRuntimeResourceInventory? {
        model.localRuntimeResources.inventory
    }

    private var selectionBinding: Binding<String?> {
        Binding(
            get: { selection?.id },
            set: { id in
                guard let id, let inventory else { selection = nil; return }
                if let volume = volumes(inventory.volumes).first(where: { "volume:\($0.id.rawValue)" == id }) {
                    selection = .volume(volume.id)
                } else if let network = networks(inventory.networks).first(where: { "network:\($0.id.rawValue)" == id }) {
                    selection = .network(network.id)
                } else if let registry = registries(inventory.registries).first(where: { "registry:\($0.endpoint.rawValue)" == id }) {
                    selection = .registry(registry.endpoint)
                }
            }
        )
    }

    private func keepSelectionVisible() {
        guard let selection, let inventory else { return }
        let visible: Bool = switch selection {
        case .volume(let id):
            volumes(inventory.volumes).contains { $0.id == id && matches($0.id.rawValue, $0.driver, $0.format) }
        case .network(let id):
            networks(inventory.networks).contains { $0.id == id && matches($0.id.rawValue, $0.mode, $0.plugin) }
        case .registry(let endpoint):
            registries(inventory.registries).contains { $0.endpoint == endpoint && matches($0.endpoint.rawValue, $0.account.rawValue) }
        default: false
        }
        if !visible { self.selection = nil }
    }

    private func volumes(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalVolumeSummary>
    ) -> [LocalVolumeSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func networks(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalNetworkSummary>
    ) -> [LocalNetworkSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func registries(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalRegistrySummary>
    ) -> [LocalRegistrySummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func matches(_ values: String...) -> Bool {
        query.isEmpty || values.joined(separator: " ")
            .localizedCaseInsensitiveContains(query)
    }

    private func format(_ bytes: UInt64?) -> String {
        bytes.map {
            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
        } ?? copy("common.unknown")
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct LocalVolumeRow: Identifiable {
    let summary: LocalVolumeSummary
    var id: String { "volume:\(summary.id.rawValue)" }
}

private struct LocalNetworkRow: Identifiable {
    let summary: LocalNetworkSummary
    var id: String { "network:\(summary.id.rawValue)" }
}

private struct LocalRegistryRow: Identifiable {
    let summary: LocalRegistrySummary
    var id: String { "registry:\(summary.endpoint.rawValue)" }
}
