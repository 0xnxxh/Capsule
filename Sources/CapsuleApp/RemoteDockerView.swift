import CapsuleCore
import SwiftUI

struct RemoteDockerView: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host

    @State private var scope = RemoteDockerResourceScope.containers
    @State private var selection: RemoteDockerResourceSelection?
    @State private var query = ""
    @State private var mutationDraft: RemoteDockerMutationDraft?

    private var presentation: RemoteDockerPresentation {
        model.remoteDockerPresentation(for: host)
    }

    private var snapshot: RemoteDockerSnapshot? {
        presentation.state.lastSuccess
    }

    private var freshness: RemoteDockerSnapshotFreshness {
        presentation.freshness(now: model.freshnessNow)
    }

    private var isRunning: Bool {
        model.activeRemoteDockerRequest?.hostID == host.id
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = RemoteDockerWorkbenchLayout(width: proxy.size.width)
            let workbench = VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                toolbar
                status
                if let snapshot {
                    discovery(snapshot)
                    resourceWorkspace(
                        snapshot,
                        layout: layout
                    )
                } else {
                    unavailableWorkspace
                }
            }
            .padding(CapsuleSpacing.md)
            .accessibilityIdentifier("docker.workbench")
            ZStack {
                if presentation.mutation.showsOverlay {
                    workbench
                        .accessibilityElement(children: .ignore)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                } else {
                    workbench
                        .accessibilityHidden(
                            layout == .overlayInspector && selection != nil
                        )
                }

                if !presentation.mutation.showsOverlay,
                   layout == .overlayInspector,
                   let snapshot,
                   selection != nil {
                    HStack(spacing: 0) {
                        theme.palette.appBackground.color.opacity(0.72)
                            .contentShape(Rectangle())
                            .onTapGesture { selection = nil }
                        inspector(snapshot)
                            .frame(
                                width: min(
                                    390,
                                    max(280, proxy.size.width * 0.86)
                                )
                            )
                            .frame(maxHeight: .infinity)
                            .shadow(radius: 16)
                    }
                }

                RemoteDockerMutationStatusView(
                    model: model,
                    host: host,
                    mutation: presentation.mutation
                )
            }
            .background(theme.palette.mainBackground.color)
        }
        .sheet(item: $mutationDraft) { draft in
            RemoteDockerMutationForm(
                host: host,
                draft: draft,
                submit: { action in
                    mutationDraft = nil
                    Task {
                        await model.prepareRemoteDockerMutation(
                            action,
                            hostID: host.id
                        )
                    }
                },
                cancel: { mutationDraft = nil }
            )
        }
        .onChange(of: host.id) { _, _ in
            scope = .containers
            selection = nil
            query = ""
        }
        .onChange(of: scope) { _, _ in
            selection = nil
            selectFirstVisibleResource()
        }
        .onChange(of: query) { _, _ in
            keepSelectionVisible()
        }
        .onChange(of: snapshot?.sampledAt) { _, _ in
            keepSelectionVisible()
        }
        .onAppear { selectFirstVisibleResource() }
        .onExitCommand {
            if selection != nil {
                selection = nil
            }
        }
    }

    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CapsuleSpacing.sm) {
                scopeControl
                Spacer(minLength: CapsuleSpacing.sm)
                sampleText
                searchField.frame(width: 180)
                scopeActions
                refreshAction
            }
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                HStack(spacing: CapsuleSpacing.sm) {
                    scopeControl
                    Spacer(minLength: CapsuleSpacing.xs)
                    scopeActions
                    refreshAction
                }
                HStack(spacing: CapsuleSpacing.sm) {
                    searchField
                    sampleText
                }
            }
        }
    }

    private var scopeControl: some View {
        CapsuleSegmentedControl(selection: $scope) { value in
            copy(value.copyKey)
        } symbol: { value in
            switch value {
            case .containers: "shippingbox"
            case .images: "square.stack.3d.up"
            case .compose: "square.3.layers.3d"
            }
        }
    }

    @ViewBuilder
    private var sampleText: some View {
        if let snapshot {
            Text(sampleLabel(snapshot))
                .font(CapsuleTypography.metadata.monospaced())
                .foregroundStyle(theme.palette.secondaryText.color)
                .lineLimit(1)
        }
    }

    private var searchField: some View {
        DockerSearchField(
            query: $query,
            placeholder: copy("docker.search.placeholder")
        )
    }

    @ViewBuilder
    private var scopeActions: some View {
        if scope == .images {
            Button(copy("docker.action.pull")) {
                draft(.imagePull)
            }
            .buttonStyle(.capsuleSecondary)
            .disabled(isRunning)
            Button(copy("docker.action.prune")) {
                draft(.imagePrune)
            }
            .buttonStyle(.capsuleDanger)
            .disabled(isRunning || snapshot?.images.isEmpty != false)
        }
    }

    private var refreshAction: some View {
        Group {
            if isRunning {
                Button(copy("common.cancel")) {
                    Task { await model.cancelRemoteDocker() }
                }
                .buttonStyle(.capsuleDanger)
            } else {
                Button(copy("docker.refresh"), systemImage: "arrow.clockwise") {
                    Task { await model.refreshRemoteDocker(hostID: host.id) }
                }
                .buttonStyle(.capsulePrimary)
                .disabled(model.vaultState != .unlocked)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if freshness.state != .neverRefreshed {
            SurfacePanel(padding: CapsuleSpacing.sm) {
                HStack(alignment: .top, spacing: CapsuleSpacing.sm) {
                    Image(systemName: freshnessIcon)
                        .foregroundStyle(freshnessColor)
                    VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                        StatusPill(
                            text: copy(freshnessTitleKey),
                            kind: freshnessKind
                        )
                        Text(freshnessDetail)
                            .font(CapsuleTypography.caption)
                            .foregroundStyle(theme.palette.secondaryText.color)
                        if let sampledAt = freshness.sampledAt {
                            Text(
                                CapsuleCopy.formatted(
                                    "docker.status.sampled.format",
                                    locale: locale,
                                    sampledAt.formatted(
                                        date: .abbreviated,
                                        time: .standard
                                    )
                                )
                            )
                            .font(CapsuleTypography.metadata.monospaced())
                            .foregroundStyle(theme.palette.tertiaryText.color)
                        }
                    }
                    Spacer(minLength: CapsuleSpacing.sm)
                    if isRunning {
                        ProgressView().controlSize(.small)
                    }
                }
            }
        }

        if presentation.auditPersistenceFailed {
            Label(
                copy("docker.audit.warning"),
                systemImage: "exclamationmark.triangle"
            )
            .font(CapsuleTypography.caption)
            .foregroundStyle(theme.palette.warning.color)
        }
    }

    private func discovery(_ snapshot: RemoteDockerSnapshot) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            ScrollView(.horizontal) {
                HStack(spacing: CapsuleSpacing.xl) {
                    DockerMetric(
                        title: copy("docker.discovery.cli"),
                        value: version(snapshot.capabilityVersion.dockerCLI)
                    )
                    DockerMetric(
                        title: copy("docker.discovery.daemon"),
                        value: snapshot.capabilityVersion.engine == nil
                            ? copy("docker.discovery.unavailable")
                            : copy("docker.discovery.accessible")
                    )
                    DockerMetric(
                        title: copy("docker.discovery.engine"),
                        value: version(snapshot.capabilityVersion.engine)
                    )
                    DockerMetric(
                        title: copy("docker.discovery.api"),
                        value: snapshot.capabilityVersion.apiVersion
                            ?? copy("common.unknown")
                    )
                    DockerMetric(
                        title: copy("docker.discovery.compose"),
                        value: composeValue(snapshot.composeAvailability)
                    )
                    DockerMetric(
                        title: copy("docker.discovery.schema"),
                        value: "v\(snapshot.capabilityVersion.schemaVersion)"
                    )
                    DockerMetric(
                        title: copy("docker.discovery.capabilities"),
                        value: snapshot.capabilityVersion.capabilities
                            .map(\.rawValue)
                            .sorted()
                            .joined(separator: " · ")
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func resourceWorkspace(
        _ snapshot: RemoteDockerSnapshot,
        layout: RemoteDockerWorkbenchLayout
    ) -> some View {
        switch layout {
        case .splitInspector:
            HStack(spacing: 0) {
                resourceTable(snapshot)
                if selection != nil {
                    inspector(snapshot)
                        .frame(width: 360)
                }
            }
        case .overlayInspector:
            resourceTable(snapshot)
        }
    }

    @ViewBuilder
    private func resourceTable(_ snapshot: RemoteDockerSnapshot) -> some View {
        let hasQuery = !query.trimmingCharacters(in: .whitespaces).isEmpty
        switch scope {
        case .containers:
            let rows = containerRows(snapshot)
            if rows.isEmpty {
                dockerEmptyState(hasQuery: hasQuery)
            } else {
                CapsuleDataTable(
                    rows: rows,
                    selection: $selection,
                    minimumWidth: 820,
                    axes: [.horizontal, .vertical]
                ) {
                    containerHeader
                } rowContent: { row in
                    containerRow(row)
                }
                .accessibilityIdentifier("docker.resource.table")
            }
        case .images:
            let rows = imageRows(snapshot)
            if rows.isEmpty {
                dockerEmptyState(hasQuery: hasQuery)
            } else {
                CapsuleDataTable(
                    rows: rows,
                    selection: $selection,
                    minimumWidth: 680,
                    axes: [.horizontal, .vertical]
                ) {
                    imageHeader
                } rowContent: { row in
                    imageRow(row)
                }
                .accessibilityIdentifier("docker.resource.table")
            }
        case .compose:
            switch snapshot.composeAvailability {
            case .unavailable(let failure):
                FailurePanel(
                    category: copy("docker.compose.unavailable.title"),
                    summary: failure.localizedMessage(locale: locale),
                    evidence: failure.evidence,
                    recovery: copy("docker.compose.unavailable.recovery"),
                    retry: {
                        Task { await model.refreshRemoteDocker(hostID: host.id) }
                    }
                )
            case .available:
                let rows = composeRows(snapshot)
                if rows.isEmpty {
                    dockerEmptyState(hasQuery: hasQuery)
                } else {
                    CapsuleDataTable(
                        rows: rows,
                        selection: $selection,
                        minimumWidth: 720,
                        axes: [.horizontal, .vertical]
                    ) {
                        composeHeader
                    } rowContent: { row in
                        composeRow(row)
                    }
                    .accessibilityIdentifier("docker.resource.table")
                }
            }
        }
    }

    private func inspector(_ snapshot: RemoteDockerSnapshot) -> some View {
        RemoteDockerResourceInspector(
            model: model,
            host: host,
            snapshot: snapshot,
            selection: selection,
            detail: presentation.detail,
            isRunning: isRunning,
            close: { selection = nil },
            mutate: draft
        )
        .accessibilityIdentifier("docker.resource.inspector")
    }

    private var unavailableWorkspace: some View {
        Group {
            if let failure = freshness.failure {
                FailurePanel(
                    category: copy(freshnessTitleKey),
                    summary: failure.localizedMessage(locale: locale),
                    evidence: failure.evidence,
                    recovery: copy("docker.status.detail.unavailable"),
                    retry: {
                        Task { await model.refreshRemoteDocker(hostID: host.id) }
                    }
                )
            } else {
                SurfacePanel {
                    CapsuleEmptyState(
                        symbol: "shippingbox",
                        title: copy("docker.empty.never.title"),
                        detail: copy("docker.empty.never.detail"),
                        actionTitle: copy("docker.refresh"),
                        action: {
                            Task {
                                await model.refreshRemoteDocker(hostID: host.id)
                            }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dockerEmptyState(hasQuery: Bool) -> some View {
        SurfacePanel {
            CapsuleEmptyState(
                symbol: hasQuery ? "line.3.horizontal.decrease.circle" : "shippingbox",
                title: copy(
                    hasQuery
                        ? "docker.empty.filter.title"
                        : "docker.empty.scope.title"
                ),
                detail: hasQuery
                    ? copy("docker.empty.filter.detail")
                    : CapsuleCopy.formatted(
                        "docker.empty.scope.detail",
                        locale: locale,
                        copy(scope.copyKey)
                    ),
                actionTitle: hasQuery ? copy("docker.filter.clear") : nil,
                action: hasQuery ? { query = "" } : nil
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("docker.resource.table")
    }

    private var containerHeader: some View {
        HStack(spacing: 0) {
            tableHeader("docker.table.name", width: 160)
            tableHeader("docker.table.image", width: 180)
            tableHeader("docker.table.status", width: 110)
            tableHeader("docker.table.cpu", width: 85)
            tableHeader("docker.table.memory", width: 140)
            tableHeader("docker.table.ports", width: 165)
        }
    }

    private func containerRow(_ row: RemoteDockerContainerRow) -> some View {
        HStack(spacing: 0) {
            resourceName(row.resource.name, symbol: "shippingbox", width: 160)
            tableValue(row.resource.image, width: 180, monospaced: true)
            HStack {
                StatusPill(
                    text: resourceState(row.resource.state),
                    kind: row.resource.state == "running" ? .healthy : .warning
                )
                Spacer()
            }
            .frame(width: 110)
            tableValue(percent(row.stats?.cpuPercent), width: 85)
            tableValue(
                row.stats.map {
                    "\($0.memoryUsage) · \(percent($0.memoryPercent))"
                } ?? "—",
                width: 140
            )
            tableValue(row.resource.ports.isEmpty ? "—" : row.resource.ports, width: 165, monospaced: true)
        }
    }

    private var imageHeader: some View {
        HStack(spacing: 0) {
            tableHeader("docker.table.repository", width: 220)
            tableHeader("docker.table.tag", width: 120)
            tableHeader("docker.table.size", width: 110)
            tableHeader("docker.table.created", width: 170)
        }
    }

    private func imageRow(_ row: RemoteDockerImageRow) -> some View {
        HStack(spacing: 0) {
            resourceName(row.resource.repository, symbol: "square.stack.3d.up", width: 220)
            tableValue(row.resource.tag, width: 120, monospaced: true)
            tableValue(row.resource.size, width: 110)
            tableValue(row.resource.createdAt, width: 170)
        }
    }

    private var composeHeader: some View {
        HStack(spacing: 0) {
            tableHeader("docker.table.project", width: 180)
            tableHeader("docker.table.status", width: 120)
            tableHeader("docker.table.services", width: 100)
            tableHeader("docker.table.containers", width: 120)
            tableHeader("docker.table.config", width: 260)
        }
    }

    private func composeRow(_ row: RemoteDockerComposeRow) -> some View {
        HStack(spacing: 0) {
            resourceName(row.project.name, symbol: "square.3.layers.3d", width: 180)
            HStack {
                StatusPill(
                    text: row.project.status,
                    kind: composeStatusKind(row.project.status)
                )
                Spacer()
            }
            .frame(width: 120)
            tableValue(String(row.services.count), width: 100)
            tableValue(String(row.containers.count), width: 120)
            tableValue(
                row.project.configFiles.isEmpty
                    ? copy("common.none")
                    : row.project.configFiles.joined(separator: ", "),
                width: 260,
                monospaced: true
            )
        }
    }

    private func tableHeader(_ key: String, width: CGFloat) -> some View {
        Text(copy(key))
            .font(CapsuleTypography.metadata.weight(.semibold))
            .foregroundStyle(theme.palette.secondaryText.color)
            .frame(width: width, alignment: .leading)
    }

    private func resourceName(
        _ value: String,
        symbol: String,
        width: CGFloat
    ) -> some View {
        HStack(spacing: CapsuleSpacing.xs) {
            Image(systemName: symbol)
                .foregroundStyle(theme.palette.accent.color)
            Text(value).lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(CapsuleTypography.label)
        .foregroundStyle(theme.palette.primaryText.color)
        .frame(width: width, alignment: .leading)
    }

    private func tableValue(
        _ value: String,
        width: CGFloat,
        monospaced: Bool = false
    ) -> some View {
        Text(value)
            .font(monospaced ? CapsuleTypography.mono : CapsuleTypography.body)
            .foregroundStyle(theme.palette.secondaryText.color)
            .lineLimit(1)
            .frame(width: width, alignment: .leading)
    }

    private func containerRows(
        _ snapshot: RemoteDockerSnapshot
    ) -> [RemoteDockerContainerRow] {
        snapshot.containers.compactMap { container in
            guard matches([
                container.name,
                container.image,
                container.state,
                container.status,
                container.ports
            ]) else { return nil }
            return RemoteDockerContainerRow(
                hostID: host.id,
                resource: container,
                stats: snapshot.stats.first {
                    $0.containerID == container.id || $0.name == container.name
                }
            )
        }
    }

    private func imageRows(
        _ snapshot: RemoteDockerSnapshot
    ) -> [RemoteDockerImageRow] {
        snapshot.images.compactMap { image in
            guard matches([
                image.repository,
                image.tag,
                image.digest,
                image.id
            ]) else { return nil }
            return RemoteDockerImageRow(hostID: host.id, resource: image)
        }
    }

    private func composeRows(
        _ snapshot: RemoteDockerSnapshot
    ) -> [RemoteDockerComposeRow] {
        snapshot.composeProjects.compactMap { project in
            let services = snapshot.composeServices.filter {
                $0.projectName == project.name
            }
            let containers = snapshot.composeContainers.filter {
                $0.composeProject == project.name
            }
            guard matches(
                [project.name, project.status]
                    + project.configFiles
                    + services.map(\.name)
                    + containers.map(\.name)
            ) else { return nil }
            return RemoteDockerComposeRow(
                hostID: host.id,
                project: project,
                services: services,
                containers: containers
            )
        }
    }

    private func matches(_ values: [String]) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return values.contains {
            $0.localizedCaseInsensitiveContains(needle)
        }
    }

    private func visibleSelections() -> [RemoteDockerResourceSelection] {
        guard let snapshot else { return [] }
        return switch scope {
        case .containers: containerRows(snapshot).map(\.id)
        case .images: imageRows(snapshot).map(\.id)
        case .compose: composeRows(snapshot).map(\.id)
        }
    }

    private func keepSelectionVisible() {
        let values = visibleSelections()
        if let selection, values.contains(selection) { return }
        selection = values.first
    }

    private func selectFirstVisibleResource() {
        guard selection == nil else { return }
        selection = visibleSelections().first
    }

    private func draft(_ kind: RemoteDockerMutationDraft.Kind) {
        mutationDraft = RemoteDockerMutationDraft(kind: kind)
    }

    private var freshnessTitleKey: String {
        switch freshness.state {
        case .neverRefreshed: "docker.status.notSampled"
        case .fresh: "docker.status.current"
        case .stale: "docker.status.stale"
        case .lastKnown: "docker.status.lastKnown"
        case .unavailable: "docker.status.unavailable"
        }
    }

    private var freshnessDetail: String {
        if let failure = freshness.failure {
            return failure.localizedMessage(locale: locale)
        }
        return switch freshness.state {
        case .neverRefreshed: copy("docker.status.detail.notSampled")
        case .fresh: copy("docker.status.detail.current")
        case .stale: copy("docker.status.detail.stale")
        case .lastKnown: copy("docker.status.detail.lastKnown")
        case .unavailable: copy("docker.status.detail.unavailable")
        }
    }

    private var freshnessIcon: String {
        switch freshness.state {
        case .fresh: "checkmark.circle"
        case .stale: "clock.badge.exclamationmark"
        case .lastKnown, .unavailable: "exclamationmark.triangle"
        case .neverRefreshed: "circle.dashed"
        }
    }

    private var freshnessColor: Color {
        switch freshness.state {
        case .fresh: theme.palette.accent.color
        case .stale: theme.palette.warning.color
        case .lastKnown, .unavailable: theme.palette.danger.color
        case .neverRefreshed: theme.palette.secondaryText.color
        }
    }

    private var freshnessKind: CapsuleStatusKind {
        switch freshness.state {
        case .fresh: .healthy
        case .stale: .warning
        case .lastKnown, .unavailable: .danger
        case .neverRefreshed: .neutral
        }
    }

    private func sampleLabel(_ snapshot: RemoteDockerSnapshot) -> String {
        CapsuleCopy.formatted(
            "docker.sample.format",
            locale: locale,
            version(snapshot.capabilityVersion.dockerCLI),
            composeValue(snapshot.composeAvailability),
            snapshot.sampledAt.formatted(date: .omitted, time: .shortened)
        )
    }

    private func version(_ value: RemoteDockerSemanticVersion?) -> String {
        value?.displayValue ?? copy("common.missing")
    }

    private func composeValue(
        _ availability: RemoteDockerSnapshot.ComposeAvailability
    ) -> String {
        switch availability {
        case .available(let version): version.displayValue
        case .unavailable: copy("docker.discovery.unavailable")
        }
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "—"
    }

    private func resourceState(_ value: String) -> String {
        switch value.lowercased() {
        case "running": copy("docker.resource.running")
        case "restarting": copy("docker.resource.restarting")
        case "exited", "stopped": copy("docker.resource.stopped")
        default: value
        }
    }

    private func composeStatusKind(_ value: String) -> CapsuleStatusKind {
        let normalized = value.lowercased()
        if normalized.contains("running") && !normalized.contains("partial") {
            return .healthy
        }
        if normalized.contains("partial") || normalized.contains("degraded") {
            return .warning
        }
        return .neutral
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct DockerSearchField: View {
    @Environment(\.capsuleTheme) private var theme
    @Binding var query: String
    let placeholder: String

    var body: some View {
        HStack(spacing: CapsuleSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.palette.secondaryText.color)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(placeholder)
            }
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .frame(minHeight: CapsuleSize.controlHeight)
        .background(
            theme.palette.raisedBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
                .stroke(theme.palette.defaultBorder.color)
        }
    }
}
