import CapsuleCore
import SwiftUI

struct LocalRuntimeView: View {
    let model: AppModel
    @Bindable private var state: LocalRuntimeFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let section: LocalRuntimeSection
    let visualFixture: VisualUIFixtureConfiguration
    @State private var selection: LocalRuntimeResourceSelection?
    @State private var query = ""
    @State private var mutationDraft: LocalRuntimeMutationDraft?
    @State private var refreshRequestedAt: ContinuousClock.Instant?

    init(
        model: AppModel,
        section: LocalRuntimeSection,
        visualFixture: VisualUIFixtureConfiguration = .current
    ) {
        self.model = model
        self._state = Bindable(model.localRuntimeState)
        self.section = section
        self.visualFixture = visualFixture
    }

    var body: some View {
        let _ = CapsulePerformanceDiagnostics.body(.localRuntime)
        GeometryReader { proxy in
            let layout = LocalRuntimeWorkbenchLayout(width: proxy.size.width)
            let workbench = VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                toolbar
                fixtureWarning
                sectionContent(layout: layout)
            }
            .padding(CapsuleSpacing.md)
            .accessibilityIdentifier("local-runtime-workbench")
            ZStack {
                if actionOverlayVisible || updateOverlayVisible {
                    workbench
                        .accessibilityElement(children: .ignore)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                } else {
                    workbench
                }
                LocalRuntimeActionView(model: model)
                LocalRuntimeUpdateOverlay(model: model)
            }
            .background(theme.palette.mainBackground.color)
        }
        .sheet(item: $mutationDraft) { draft in
            LocalRuntimeMutationForm(
                model: model,
                draft: draft,
                cancel: { mutationDraft = nil }
            )
            .environment(\.locale, locale)
        }
        .onChange(of: section) { _, _ in
            selection = nil
            query = ""
        }
        .onChange(of: state.resources.isRefreshing) { _, refreshing in
            guard refreshing, let refreshRequestedAt else { return }
            CapsulePerformanceDiagnostics.feedback(
                .localRuntimeRefresh,
                milliseconds: milliseconds(since: refreshRequestedAt)
            )
            self.refreshRequestedAt = nil
        }
        .task {
            if visualFixture.kind == .localRuntime { return }
            if model.localRuntimeDependencies.runsUISmoke {
                await model.runLocalRuntimeUISmoke()
            } else {
                await model.refreshLocalRuntime()
            }
        }
        .accessibilityIdentifier("local-runtime-view")
    }

    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CapsuleSpacing.sm) {
                titleBlock
                Spacer(minLength: CapsuleSpacing.sm)
                sampleLabel
                if isResourceSection { searchField.frame(width: 190) }
                sectionActions
                    .disabled(!state.resources.allowsMutation)
                refreshButton
            }
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                HStack(spacing: CapsuleSpacing.sm) {
                    titleBlock
                    Spacer(minLength: CapsuleSpacing.xs)
                    sectionActions
                        .disabled(!state.resources.allowsMutation)
                    refreshButton
                }
                HStack(spacing: CapsuleSpacing.sm) {
                    if isResourceSection { searchField }
                    sampleLabel
                }
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
            Text(copy("runtime.workbench.title"))
                .font(CapsuleTypography.pageTitle)
                .foregroundStyle(theme.palette.primaryText.color)
            Text(copy(section.copyKey))
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.secondaryText.color)
        }
    }

    @ViewBuilder
    private var sampleLabel: some View {
        if let dashboard = model.localRuntimeDashboard {
            Text(
                CapsuleCopy.formatted(
                    "runtime.sample.format",
                    locale: locale,
                    dashboard.cliVersion,
                    dashboard.sampledAt.formatted(date: .abbreviated, time: .shortened)
                )
            )
            .font(CapsuleTypography.metadata.monospaced())
            .foregroundStyle(theme.palette.secondaryText.color)
            .lineLimit(1)
        }
    }

    private var searchField: some View {
        CapsuleSearchField(
            label: copy("runtime.search.label"),
            placeholder: copy("runtime.search.placeholder"),
            text: $query,
            identifier: "local-runtime-resource-search",
            clearLabel: copy("runtime.search.clear")
        )
    }

    @ViewBuilder
    private var sectionActions: some View {
        switch section {
        case .containers:
            Button(copy("runtime.action.run")) { mutationDraft = .containerRun }
                .buttonStyle(.capsulePrimary)
        case .images:
            Button(copy("runtime.action.pull")) { mutationDraft = .imagePull }
                .buttonStyle(.capsuleSecondary)
            Button(copy("runtime.action.build")) { mutationDraft = .imageBuild }
                .buttonStyle(.capsulePrimary)
            Button(copy("runtime.action.prune")) {
                model.prepareLocalRuntimeImagePrune(allUnused: true)
            }
            .buttonStyle(.capsuleDanger)
        case .volumes:
            Button(copy("runtime.action.create")) { mutationDraft = .volumeCreate }
                .buttonStyle(.capsulePrimary)
            Button(copy("runtime.action.prune")) {
                model.prepareLocalRuntimeVolumePrune()
            }
            .buttonStyle(.capsuleDanger)
        case .networks:
            Button(copy("runtime.action.create")) { mutationDraft = .networkCreate }
                .buttonStyle(.capsulePrimary)
            Button(copy("runtime.action.prune")) {
                model.prepareLocalRuntimeNetworkPrune()
            }
            .buttonStyle(.capsuleDanger)
        case .registries:
            Button(copy("runtime.action.login")) { mutationDraft = .registryLogin }
                .buttonStyle(.capsulePrimary)
        case .system:
            Button(copy("runtime.update.check")) {
                model.startLocalRuntimePreparation()
            }
            .buttonStyle(.capsulePrimary)
            .disabled(state.operationTask != nil)
        case .dashboard, .history, .diagnostics:
            EmptyView()
        }
    }

    private var refreshButton: some View {
        Group {
            if state.resourceTask != nil
                || state.operationTask != nil {
                Button(copy("common.cancel")) {
                    Task { await model.cancelCurrentOperation() }
                }
                .buttonStyle(.capsuleDanger)
            } else {
                Button(copy("runtime.action.refresh"), systemImage: "arrow.clockwise") {
                    refreshRequestedAt = .now
                    CapsulePerformanceDiagnostics.interaction(.localRuntimeRefresh)
                    Task { await refreshResources() }
                }
                .buttonStyle(.capsuleSecondary)
            }
        }
    }

    @MainActor
    private func refreshResources() async {
        if visualFixture.kind == .localRuntime {
            do {
                let previousDiscovery = state.discovery.snapshot
                let previousResources = state.resources.inventory
                state.discovery = .loading(previous: previousDiscovery)
                state.resources = .refreshing(previous: previousResources)
                try await Task.sleep(for: .milliseconds(50))
                try LocalRuntimeUIFixture.applyIfEnabled(to: model)
            } catch {
                model.show(error)
            }
        } else {
            await model.refreshLocalRuntime()
        }
    }

    private func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let components = start.duration(to: .now).components
        return Double(components.seconds) * 1_000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }

    @ViewBuilder
    private var fixtureWarning: some View {
        if model.localRuntimeDependencies.isFixture {
            SurfacePanel(padding: CapsuleSpacing.sm) {
                Label(
                    copy("runtime.fixture.warning"),
                    systemImage: "testtube.2"
                )
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.warning.color)
            }
        }
    }

    @ViewBuilder
    private func sectionContent(layout: LocalRuntimeWorkbenchLayout) -> some View {
        switch section {
        case .dashboard:
            ScrollView {
                VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                    LocalRuntimeDiscoveryPanel(state: state)
                    LocalRuntimeDashboardHistoryView(
                        model: model,
                        sections: [.dashboard]
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .containers, .images:
            LocalRuntimeResourcesView(
                model: model,
                section: section,
                layout: layout,
                selection: $selection,
                query: $query,
                mutationDraft: $mutationDraft
            )
        case .volumes, .networks, .registries:
            LocalRuntimeManagedResourcesView(
                model: model,
                section: section,
                layout: layout,
                selection: $selection,
                query: $query,
                mutationDraft: $mutationDraft
            )
        case .system:
            ScrollView {
                LocalRuntimeCoreView(model: model, section: .system)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .history:
            ScrollView {
                LocalRuntimeDashboardHistoryView(model: model, sections: [.history])
            }
        case .diagnostics:
            ScrollView {
                LocalRuntimeDashboardHistoryView(model: model, sections: [.diagnostics])
            }
        }
    }

    private var isResourceSection: Bool {
        switch section {
        case .containers, .images, .volumes, .networks, .registries: true
        case .dashboard, .system, .history, .diagnostics: false
        }
    }

    private var actionOverlayVisible: Bool {
        switch state.resourceAction {
        case .idle: false
        case .reviewing: true
        case .preparing, .executing, .finished, .failed: false
        }
    }

    private var updateOverlayVisible: Bool {
        switch state.update {
        case .idle: false
        case .reviewing: true
        case .preparing, .executing, .finished, .failed: false
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

struct RuntimeFactRow: View {
    @Environment(\.capsuleTheme) private var theme
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CapsuleSpacing.sm) {
            Text(title)
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.secondaryText.color)
                .frame(width: 140, alignment: .leading)
            Text(value)
                .font(CapsuleTypography.mono)
                .foregroundStyle(theme.palette.primaryText.color)
                .textSelection(.enabled)
        }
    }
}

struct RuntimeFactList: View {
    let facts: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                RuntimeFactRow(title: fact.0, value: fact.1)
            }
        }
    }
}

private struct LocalRuntimeDiscoveryPanel: View {
    @Bindable var state: LocalRuntimeFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                CapsuleSectionHeader(
                    title: copy("runtime.discovery.title"),
                    detail: copy("runtime.discovery.detail")
                )
                switch state.discovery {
                case .idle:
                    Text(copy("runtime.discovery.idle"))
                        .foregroundStyle(theme.palette.secondaryText.color)
                case .loading(let previous):
                    if let previous {
                        discoveryFacts(previous)
                        ProgressView(copy("runtime.discovery.loading"))
                            .controlSize(.small)
                    } else {
                        ProgressView(copy("runtime.discovery.loading"))
                    }
                case .loaded(let snapshot):
                    discoveryFacts(snapshot)
                }
            }
        }
    }

    @ViewBuilder
    private func discoveryFacts(_ snapshot: LocalRuntimeDiscoverySnapshot) -> some View {
        RuntimeFactRow(title: copy("runtime.fact.host"), value: snapshot.hostSupport.displayValue)
        RuntimeFactRow(title: copy("runtime.fact.platform"), value: platform(snapshot))
        RuntimeFactRow(title: copy("runtime.fact.binary"), value: snapshot.binaryState.displayValue)
        RuntimeFactRow(title: copy("runtime.fact.cli"), value: snapshot.versionState.displayValue)
        RuntimeFactRow(title: copy("runtime.fact.service"), value: snapshot.serviceState.state.rawValue)
        RuntimeFactRow(title: copy("runtime.fact.running"), value: snapshot.runningResources.displayValue)
        RuntimeFactRow(
            title: copy("runtime.fact.sampled"),
            value: snapshot.sampledAt.formatted(date: .abbreviated, time: .standard)
        )
    }

    private func platform(_ snapshot: LocalRuntimeDiscoverySnapshot) -> String {
        let version = snapshot.platform.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion) · \(snapshot.platform.architecture) · \(snapshot.platform.buildVersion)"
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
