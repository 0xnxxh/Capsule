import CapsuleCore
import SwiftUI

struct LocalRuntimeView: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let section: LocalRuntimeSection
    let visualFixture: VisualUIFixtureConfiguration
    @State private var selection: LocalRuntimeResourceSelection?
    @State private var query = ""
    @State private var mutationDraft: LocalRuntimeMutationDraft?

    init(
        model: AppModel,
        section: LocalRuntimeSection,
        visualFixture: VisualUIFixtureConfiguration = .current
    ) {
        self.model = model
        self.section = section
        self.visualFixture = visualFixture
    }

    var body: some View {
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
        }
        .onChange(of: section) { _, _ in
            selection = nil
            query = ""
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
                refreshButton
            }
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                HStack(spacing: CapsuleSpacing.sm) {
                    titleBlock
                    Spacer(minLength: CapsuleSpacing.xs)
                    sectionActions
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
        CapsuleField(
            label: copy("runtime.search.label"),
            hint: nil,
            error: nil
        ) {
            HStack(spacing: CapsuleSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(theme.palette.secondaryText.color)
                TextField(copy("runtime.search.placeholder"), text: $query)
                    .accessibilityIdentifier("local-runtime-resource-search")
                if !query.isEmpty {
                    CapsuleIconButton(
                        symbol: "xmark.circle.fill",
                        label: copy("runtime.search.clear"),
                        help: copy("runtime.search.clear"),
                        identifier: "local-runtime-resource-search.clear"
                    ) { query = "" }
                }
            }
        }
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
            .disabled(model.localRuntimeOperationTask != nil)
        case .dashboard, .history, .diagnostics:
            EmptyView()
        }
    }

    private var refreshButton: some View {
        Group {
            if model.localRuntimeResourceTask != nil
                || model.localRuntimeOperationTask != nil {
                Button(copy("common.cancel")) {
                    Task { await model.cancelCurrentOperation() }
                }
                .buttonStyle(.capsuleDanger)
            } else {
                Button(copy("runtime.action.refresh"), systemImage: "arrow.clockwise") {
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
                try LocalRuntimeUIFixture.applyIfEnabled(to: model)
            } catch {
                model.show(error)
            }
        } else {
            await model.refreshLocalRuntime()
        }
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
                    LocalRuntimeDiscoveryPanel(model: model)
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
        switch model.localRuntimeResourceAction {
        case .idle: false
        case .preparing, .reviewing, .executing, .finished, .failed: true
        }
    }

    private var updateOverlayVisible: Bool {
        switch model.localRuntimeUpdate {
        case .idle: false
        case .preparing, .reviewing, .executing, .finished, .failed: true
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

private struct LocalRuntimeDiscoveryPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                CapsuleSectionHeader(
                    title: copy("runtime.discovery.title"),
                    detail: copy("runtime.discovery.detail")
                )
                switch model.localRuntimeDiscovery {
                case .idle:
                    Text(copy("runtime.discovery.idle"))
                        .foregroundStyle(theme.palette.secondaryText.color)
                case .loading:
                    ProgressView(copy("runtime.discovery.loading"))
                case .loaded(let snapshot):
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
            }
        }
    }

    private func platform(_ snapshot: LocalRuntimeDiscoverySnapshot) -> String {
        let version = snapshot.platform.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion) · \(snapshot.platform.architecture) · \(snapshot.platform.buildVersion)"
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
