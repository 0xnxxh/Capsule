import CapsuleCore
import SwiftUI

struct LocalRuntimeResourcesView: View {
    let model: AppModel
    @Bindable private var state: LocalRuntimeFeatureState
    @Bindable private var streamingState: StreamingPresentationFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let section: LocalRuntimeSection
    let layout: LocalRuntimeWorkbenchLayout
    @Binding var selection: LocalRuntimeResourceSelection?
    @Binding var query: String

    init(
        model: AppModel,
        section: LocalRuntimeSection,
        layout: LocalRuntimeWorkbenchLayout,
        selection: Binding<LocalRuntimeResourceSelection?>,
        query: Binding<String>,
        mutationDraft: Binding<LocalRuntimeMutationDraft?>
    ) {
        self.model = model
        self.section = section
        self.layout = layout
        self._selection = selection
        self._query = query
        self._mutationDraft = mutationDraft
        self._state = Bindable(model.localRuntimeState)
        self._streamingState = Bindable(model.streamingState)
    }
    @Binding var mutationDraft: LocalRuntimeMutationDraft?

    var body: some View {
        Group {
            switch state.resources {
            case .idle:
                empty(
                    title: copy("runtime.empty.refresh.title"),
                    detail: copy("runtime.empty.refresh.detail")
                )
            case .refreshing(let previous):
                if let previous {
                    resourceWorkspace(
                        previous,
                        retainedFailure: nil,
                        isRefreshing: true
                    )
                } else {
                    SurfacePanel {
                        ProgressView(copy("runtime.loading.resources"))
                    }
                }
            case .failed(let lastKnown, let failure):
                if let lastKnown {
                    resourceWorkspace(lastKnown, retainedFailure: failure)
                } else {
                    FailurePanel(
                        category: copy("runtime.failure.title"),
                        summary: failure.localizedMessage(locale: locale),
                        evidence: nil,
                        recovery: copy("runtime.failure.recovery"),
                        retry: { Task { await model.refreshLocalRuntime() } }
                    )
                }
            case .loaded(let inventory):
                resourceWorkspace(inventory, retainedFailure: nil)
            }
        }
        .onChange(of: section) { _, _ in selection = nil }
        .onChange(of: query) { _, _ in keepSelectionVisible() }
        .onExitCommand { selection = nil }
    }

    private func resourceWorkspace(
        _ inventory: LocalRuntimeResourceInventory,
        retainedFailure: LocalRuntimeActionFailure?,
        isRefreshing: Bool = false
    ) -> some View {
        let workspace = VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
            if isRefreshing { refreshBanner(inventory) }
            if let retainedFailure {
                lastKnownBanner(retainedFailure, inventory: inventory)
            }
            statusBanner(inventory)
            table(inventory)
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
        .accessibilityIdentifier("local-runtime-resource-refreshing")
    }

    @ViewBuilder
    private func table(_ inventory: LocalRuntimeResourceInventory) -> some View {
        switch section {
        case .containers:
            let rows = containers(inventory.containers)
                .filter { matches($0.id.rawValue, $0.imageReference, $0.state.rawValue) }
                .map(LocalContainerRow.init)
            if rows.isEmpty { tableEmpty(hasFilter: !query.isEmpty) }
            else {
                CapsuleDataTable(
                    rows: rows,
                    selection: selectionBinding,
                    minimumWidth: 720,
                    axes: [.horizontal, .vertical]
                ) {
                    containerColumns
                } rowContent: { row in
                    containerColumns(row)
                }
            }
        case .images:
            let rows = images(inventory.images)
                .filter { matches($0.reference.rawValue, $0.digest) }
                .map(LocalImageRow.init)
            if rows.isEmpty { tableEmpty(hasFilter: !query.isEmpty) }
            else {
                CapsuleDataTable(
                    rows: rows,
                    selection: selectionBinding,
                    minimumWidth: 700,
                    axes: [.horizontal, .vertical]
                ) {
                    imageColumns
                } rowContent: { row in
                    imageColumns(row)
                }
            }
        default:
            EmptyView()
        }
    }

    private var containerColumns: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableHeaderCell(text: copy("runtime.table.id"), width: 180)
            CapsuleTableHeaderCell(text: copy("runtime.table.image"), width: 210)
            CapsuleTableHeaderCell(text: copy("runtime.table.state"), width: 100)
            CapsuleTableHeaderCell(text: copy("runtime.table.cpuTime"), width: 90)
            CapsuleTableHeaderCell(text: copy("runtime.table.memory"), width: 120)
            CapsuleTableHeaderCell(text: copy("runtime.table.attachments"), width: 120)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
    }

    private func containerColumns(_ row: LocalContainerRow) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableValueCell(
                text: row.summary.id.rawValue,
                width: 180,
                monospaced: true
            )
            CapsuleTableValueCell(text: row.summary.imageReference, width: 210)
            StatusPill(
                text: copy("runtime.container.state.\(row.summary.state.rawValue)"),
                kind: row.summary.state == .running ? .healthy : .warning
            )
            .frame(width: 100, alignment: .leading)
            CapsuleTableValueCell(
                text: cpu(row.summary),
                width: 90,
                monospaced: true
            )
            CapsuleTableValueCell(
                text: memory(row.summary),
                width: 120,
                monospaced: true
            )
            CapsuleTableValueCell(
                text: CapsuleCopy.formatted(
                    "runtime.table.attachments.format",
                    locale: locale,
                    row.summary.mountCount,
                    row.summary.networkCount
                ),
                width: 120
            )
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .accessibilityIdentifier("local-runtime-container-\(row.summary.id.rawValue)")
    }

    private var imageColumns: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableHeaderCell(text: copy("runtime.table.reference"), width: 240)
            CapsuleTableHeaderCell(text: copy("runtime.table.digest"), width: 210)
            CapsuleTableHeaderCell(text: copy("runtime.table.variants"), width: 100)
            CapsuleTableHeaderCell(text: copy("runtime.table.size"), width: 120)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
    }

    private func imageColumns(_ row: LocalImageRow) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleTableValueCell(
                text: row.summary.reference.rawValue,
                width: 240,
                monospaced: true
            )
            CapsuleTableValueCell(
                text: row.summary.digest,
                width: 210,
                monospaced: true
            )
            CapsuleTableValueCell(text: "\(row.summary.variants.count)", width: 100)
            CapsuleTableValueCell(
                text: ByteCountFormatter.string(
                    fromByteCount: row.summary.variants.reduce(0) { $0 + $1.sizeBytes },
                    countStyle: .file
                ),
                width: 120
            )
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .accessibilityIdentifier("local-runtime-image-\(row.summary.reference.rawValue)")
    }

    @ViewBuilder
    private func inspector(_ inventory: LocalRuntimeResourceInventory) -> some View {
        switch selection {
        case .container(let id):
            if let item = containers(inventory.containers).first(where: { $0.id == id }) {
                ResourceInspector(
                    title: copy("runtime.inspector.container"),
                    identity: item.id.rawValue
                ) {
                    RuntimeFactList(facts: [
                        (copy("runtime.table.image"), item.imageReference),
                        (copy("runtime.table.state"), item.state.rawValue),
                        (copy("runtime.table.cpuTime"), cpu(item)),
                        (copy("runtime.table.memory"), memory(item)),
                        (copy("runtime.fact.mounts"), "\(item.mountCount)"),
                        (copy("runtime.fact.networks"), "\(item.networkCount)")
                    ])
                    detailPresentation
                    logPresentation
                } actions: {
                    containerActions(item)
                }
                .task { model.selectLocalRuntimeContainer(item) }
            }
        case .image(let reference):
            if let item = images(inventory.images).first(where: { $0.reference == reference }) {
                ResourceInspector(
                    title: copy("runtime.inspector.image"),
                    identity: item.reference.rawValue
                ) {
                    RuntimeFactList(facts: [
                        (copy("runtime.table.digest"), item.digest),
                        (copy("runtime.table.variants"), "\(item.variants.count)"),
                        (copy("runtime.table.size"), ByteCountFormatter.string(
                            fromByteCount: item.variants.reduce(0) { $0 + $1.sizeBytes },
                            countStyle: .file
                        ))
                    ])
                    detailPresentation
                } actions: {
                    imageActions(item)
                }
                .task { model.selectLocalRuntimeImage(item) }
            }
        default:
            EmptyView()
        }
    }

    private func containerActions(_ item: LocalContainerSummary) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            HStack {
                Button(copy("runtime.action.logs")) {
                    model.startLocalRuntimeLogs(item)
                }
                .buttonStyle(.capsuleSecondary)
                if item.state == .stopped {
                    Button(copy("runtime.action.start")) {
                        model.prepareLocalRuntimeContainerStart(item)
                    }
                    .buttonStyle(.capsulePrimary)
                } else {
                    Button(copy("runtime.action.stop")) {
                        model.prepareLocalRuntimeContainerStop(item, timeoutSeconds: 30)
                    }
                    .buttonStyle(.capsuleSecondary)
                }
            }
            HStack {
                Button(copy("runtime.action.kill")) {
                    model.prepareLocalRuntimeContainerKill(item)
                }
                .buttonStyle(.capsuleDanger)
                Button(copy("common.delete")) {
                    model.prepareLocalRuntimeContainerDelete(item, force: true)
                }
                .buttonStyle(.capsuleDanger)
            }
        }
        .disabled(state.resourceTask != nil)
    }

    private func imageActions(_ item: LocalImageSummary) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Button(copy("runtime.action.push")) {
                model.prepareLocalRuntimeImagePush(item)
            }
            .buttonStyle(.capsuleSecondary)
            Button(copy("runtime.action.tag")) {
                mutationDraft = .imageTag(item)
            }
            .buttonStyle(.capsuleSecondary)
            Button(copy("common.delete")) {
                model.prepareLocalRuntimeImageDelete(item, force: true)
            }
            .buttonStyle(.capsuleDanger)
        }
        .disabled(state.resourceTask != nil)
    }

    @ViewBuilder
    private var detailPresentation: some View {
        switch state.detail {
        case .loading:
            ProgressView(copy("runtime.loading.detail"))
        case .failed(let failure):
            Text(failure.localizedMessage(locale: locale))
                .foregroundStyle(theme.palette.warning.color)
        case .container(let detail):
            RuntimeFactList(facts: [
                (copy("runtime.fact.readOnly"), yesNo(detail.readOnly)),
                (copy("runtime.fact.mounts"), detail.mountSources.joined(separator: ", ").nilIfEmpty ?? copy("common.none")),
                (copy("runtime.fact.networks"), detail.networkNames.joined(separator: ", ").nilIfEmpty ?? copy("common.none"))
            ])
        case .image(let detail):
            RuntimeFactList(facts: [
                (copy("runtime.table.variants"), "\(detail.summary.variants.count)")
            ])
        case .idle, .volume, .network:
            EmptyView()
        }
    }

    @ViewBuilder
    private var logPresentation: some View {
        if let logs = streamingState.localRuntimeLogs {
            Divider()
            Text(copy("runtime.logs.title"))
                .font(CapsuleTypography.label)
            Text(logs.output.isEmpty ? copy("runtime.logs.waiting") : logs.output)
                .font(CapsuleTypography.mono)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func statusBanner(_ inventory: LocalRuntimeResourceInventory) -> some View {
        let availability = section == .containers
            ? inventory.containers.availability
            : inventory.images.availability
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
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        }
    }

    private func lastKnownBanner(
        _ failure: LocalRuntimeActionFailure,
        inventory: LocalRuntimeResourceInventory
    ) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            HStack(alignment: .top, spacing: CapsuleSpacing.sm) {
                Image(systemName: "clock.badge.exclamationmark")
                    .foregroundStyle(theme.palette.warning.color)
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    StatusPill(text: copy("runtime.status.lastKnown"), kind: .warning)
                    Text(failure.localizedMessage(locale: locale))
                        .font(CapsuleTypography.caption)
                }
                Spacer()
                Text(inventory.attemptedAt.formatted(date: .abbreviated, time: .standard))
                    .font(CapsuleTypography.metadata.monospaced())
            }
        }
        .accessibilityIdentifier("local-runtime-resources-last-known")
    }

    private func tableEmpty(hasFilter: Bool) -> some View {
        empty(
            title: copy(hasFilter ? "runtime.empty.filter.title" : "runtime.empty.resource.title"),
            detail: copy(hasFilter ? "runtime.empty.filter.detail" : "runtime.empty.resource.detail")
        )
    }

    private func empty(title: String, detail: String) -> some View {
        SurfacePanel {
            CapsuleEmptyState(
                symbol: query.isEmpty ? section.symbol : "line.3.horizontal.decrease.circle",
                title: title,
                detail: detail,
                actionTitle: query.isEmpty ? nil : copy("runtime.search.clear"),
                action: query.isEmpty ? nil : { query = "" }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectionBinding: Binding<String?> {
        Binding(
            get: { selection?.id },
            set: { id in
                guard let id else { selection = nil; return }
                if let container = currentContainers.first(where: { "container:\($0.id.rawValue)" == id }) {
                    selection = .container(container.id)
                } else if let image = currentImages.first(where: { "image:\($0.reference.rawValue)" == id }) {
                    selection = .image(image.reference)
                }
            }
        )
    }

    private var currentInventory: LocalRuntimeResourceInventory? {
        state.resources.inventory
    }

    private var currentContainers: [LocalContainerSummary] {
        currentInventory.map { containers($0.containers) } ?? []
    }

    private var currentImages: [LocalImageSummary] {
        currentInventory.map { images($0.images) } ?? []
    }

    private func keepSelectionVisible() {
        guard let selection else { return }
        let visible: Bool = switch selection {
        case .container(let id):
            currentContainers.contains { $0.id == id && matches($0.id.rawValue, $0.imageReference, $0.state.rawValue) }
        case .image(let reference):
            currentImages.contains { $0.reference == reference && matches($0.reference.rawValue, $0.digest) }
        default: false
        }
        if !visible { self.selection = nil }
    }

    private func containers(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalContainerSummary>
    ) -> [LocalContainerSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func images(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalImageSummary>
    ) -> [LocalImageSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func matches(_ values: String...) -> Bool {
        query.isEmpty || values.joined(separator: " ")
            .localizedCaseInsensitiveContains(query)
    }

    private func cpu(_ item: LocalContainerSummary) -> String {
        guard let stats = state.stats,
              let usage = stats.values.first(where: { $0.id == item.id })?
                .cpuUsageMicroseconds else {
            return copy("common.unknown")
        }
        let seconds = LocalRuntimeMetrics.cpuSeconds(usageMicroseconds: usage)
        if seconds < 1 {
            return CapsuleCopy.formatted(
                "runtime.value.milliseconds",
                locale: locale,
                (seconds * 1_000).formatted(
                    .number.precision(.fractionLength(0))
                )
            )
        }
        return CapsuleCopy.formatted(
            "runtime.value.seconds",
            locale: locale,
            seconds.formatted(.number.precision(.fractionLength(1)))
        )
    }

    private func memory(_ item: LocalContainerSummary) -> String {
        guard let bytes = state.stats?.values.first(where: { $0.id == item.id })?
            .memoryUsageBytes else { return copy("common.unknown") }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    private func yesNo(_ value: Bool) -> String {
        copy(value ? "runtime.value.yes" : "runtime.value.no")
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct LocalContainerRow: Identifiable {
    let summary: LocalContainerSummary
    var id: String { "container:\(summary.id.rawValue)" }
}

private struct LocalImageRow: Identifiable {
    let summary: LocalImageSummary
    var id: String { "image:\(summary.reference.rawValue)" }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
