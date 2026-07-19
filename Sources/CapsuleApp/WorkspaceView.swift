import SwiftUI

struct WorkspaceView: View {
    let model: AppModel
    @Bindable private var workspaceState: WorkspaceFeatureState
    @Bindable private var securityState: SecurityPromptFeatureState
    @Bindable private var terminalState: TerminalFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var editorDraft: HostDraft?
    @State private var showingVault = false
    @State private var showingDelete = false
    @State private var deleteCredential = false
    @State private var showingContextDrawer = false
    @State private var showingSidebarOverlay = false
    @State private var runtimeSection = LocalRuntimeSection.dashboard
    @AppStorage(AppPreferenceKeys.sidebarExpanded)
    private var sidebarExpanded = true
    let visualFixture: VisualUIFixtureConfiguration

    init(
        model: AppModel,
        visualFixture: VisualUIFixtureConfiguration = .current
    ) {
        self.model = model
        self._workspaceState = Bindable(model.workspaceState)
        self._securityState = Bindable(model.securityState)
        self._terminalState = Bindable(model.terminalState)
        self.visualFixture = visualFixture
    }
    @FocusState private var workspaceFocus: WorkspaceFocus?

    var body: some View {
        let _ = CapsulePerformanceDiagnostics.body(.workspace)
        GeometryReader { geometry in
            let layout = WorkspaceLayoutMode(width: geometry.size.width)
            let chrome = SidebarChrome.resolve(
                width: geometry.size.width,
                sidebarExpanded: sidebarExpanded
            )
            let showSidebarOverlay =
                showingSidebarOverlay
                && sidebarExpanded
                && chrome.requiresOverlayForLabels
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ApplicationSidebar(
                        model: model,
                        showingVault: $showingVault,
                        sidebarExpanded: sidebarExpandedBinding,
                        showsLabels: chrome.showsDockedLabels,
                        isOverlayPresentation: false,
                        contextUsesDrawer: !layout.keepsContextNavigationVisible,
                        chromeIsExpanded:
                            chrome.showsDockedLabels || showSidebarOverlay,
                        iconRailWidth: chrome.iconWidth,
                        workspaceFocus: $workspaceFocus,
                        openContext: openContextDrawer,
                        requestExpand: {
                            requestExpandedSidebar(width: geometry.size.width)
                        },
                        onCollapse: collapseSidebarChrome
                    )
                    .frame(width: chrome.dockedWidth)
                    .zIndex(showSidebarOverlay ? 2 : 0)

                    if layout.keepsContextNavigationVisible,
                       showsContextNavigation {
                        contextNavigation(layout: layout, isDrawer: false)
                            .frame(width: layout.railWidth)
                    }

                    detail(layout: layout)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityHidden(
                    (showingContextDrawer
                        && !layout.keepsContextNavigationVisible)
                    || showSidebarOverlay
                )

                if showingContextDrawer && !layout.keepsContextNavigationVisible {
                    contextDrawer(layout: layout, chrome: chrome)
                }

                if showSidebarOverlay {
                    sidebarOverlay(layout: layout, chrome: chrome)
                }
            }
            .background(theme.palette.appBackground.color)
            .onChange(of: layout) { _, newLayout in
                if newLayout.keepsContextNavigationVisible {
                    showingContextDrawer = false
                }
                // Leaving narrow dismisses labeled overlay; entering narrow while
                // expanded keeps preference but does not auto-open the overlay.
                if newLayout != .narrow {
                    showingSidebarOverlay = false
                }
            }
            .onChange(of: sidebarExpanded) { _, expanded in
                if !expanded {
                    showingSidebarOverlay = false
                }
            }
            .onChange(of: workspaceState.destination) { _, destination in
                if destination != .localRuntime {
                    runtimeSection = .dashboard
                }
                Task { @MainActor in
                    await Task.yield()
                    CapsulePerformanceDiagnostics.feedback(.workspaceNavigation)
                }
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .onAppear {
            guard visualFixture.kind == .localRuntime else { return }
            runtimeSection = .containers
        }
        .onChange(of: workspaceState.shellCommand) { _, command in
            guard command == .focusHostSearch,
                  workspaceState.destination == .allHosts
                    || workspaceState.destination == .unhealthy else {
                return
            }
            if !showingContextDrawer {
                openContextDrawer()
            }
        }
        .sheet(item: $editorDraft) { draft in
            HostEditorSheet(
                model: model,
                initialDraft: draft,
                isNew: draft.hostID == nil
            )
            .environment(\.locale, locale)
        }
        .sheet(isPresented: $showingVault) {
            VaultSheet(model: model)
                .environment(\.locale, locale)
        }
        .sheet(item: Binding(
            get: {
                guard securityState.pendingTrust?.terminalRequest == nil else {
                    return nil
                }
                return securityState.pendingTrust
            },
            set: { securityState.pendingTrust = $0 }
        )) { trust in
            KnownHostSheet(model: model, trust: trust)
                .environment(\.locale, locale)
        }
        .sheet(
            isPresented: Binding(
                get: { terminalState.presentation != nil },
                set: {
                    if !$0, terminalState.presentation?.isTerminal == true {
                        Task { await model.dismissTerminal() }
                    } else if !$0 {
                        Task { await model.abortPendingTerminal() }
                    }
                }
            )
        ) {
            TerminalView(model: model)
                .environment(\.locale, locale)
                .interactiveDismissDisabled(
                    terminalState.presentation?.isTerminal != true
                )
        }
        .sheet(
            isPresented: Binding(
                get: {
                    guard case .terminal = securityState.pendingPassphrase else {
                        return securityState.pendingPassphrase != nil
                    }
                    return false
                },
                set: { if !$0 { securityState.pendingPassphrase = nil } }
            )
        ) {
            PassphraseSheet(model: model)
                .environment(\.locale, locale)
        }
        .sheet(isPresented: $showingDelete) {
            CapsuleModal {
                CapsuleSectionHeader(
                    title: copy("host.delete.title"),
                    detail: copy("host.delete.detail")
                )
            } bodyContent: {
                CapsuleToggle(
                    isOn: $deleteCredential,
                    label: copy("host.delete.credential"),
                    detail: copy("host.delete.credential.detail")
                )
            } footer: {
                HStack {
                    Button(copy("common.cancel")) { showingDelete = false }
                        .buttonStyle(.capsuleSecondary)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(copy("host.delete.confirm")) {
                        guard let host = model.selectedHost else { return }
                        showingDelete = false
                        Task {
                            await model.deleteHost(
                                host,
                                deleteCredential: deleteCredential
                            )
                        }
                    }
                    .buttonStyle(.capsuleDanger)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .capsuleSheet(width: 560, minHeight: 300, idealHeight: 380)
            .environment(\.locale, locale)
        }
        .overlay {
            if let blocker = workspaceState.startupBlocker {
                FailurePanel(
                    category: copy("shell.startup.category"),
                    summary: blocker,
                    evidence: nil,
                    recovery: copy("shell.startup.recovery"),
                    retry: nil
                )
                .padding(CapsuleSpacing.xl)
                .frame(maxWidth: 560)
                .background(theme.palette.appBackground.color.opacity(0.96))
            } else if !workspaceState.isReady {
                SurfacePanel {
                    ProgressView(copy("shell.startup.loading"))
                }
            }
        }
        .capsuleErrorOverlay(message: $securityState.alertMessage)
    }

    private var showsContextNavigation: Bool {
        switch workspaceState.destination {
        case .allHosts, .unhealthy, .localRuntime: true
        case .snippets, .audit, .settings: false
        }
    }

    private func openContextDrawer() {
        guard showsContextNavigation else { return }
        showingContextDrawer = true
        Task { @MainActor in
            await Task.yield()
            workspaceFocus = .drawerClose
        }
    }

    private func closeContextDrawer() {
        showingContextDrawer = false
        Task { @MainActor in
            await Task.yield()
            workspaceFocus = workspaceState.destination == .localRuntime
                ? .localRuntimeContext
                : .hostsContext
        }
    }

    @ViewBuilder
    private func contextNavigation(
        layout: WorkspaceLayoutMode,
        isDrawer: Bool
    ) -> some View {
        switch workspaceState.destination {
        case .localRuntime:
            LocalRuntimeNavigation(
                model: model,
                selection: $runtimeSection,
                isDrawer: isDrawer,
                workspaceFocus: $workspaceFocus,
                close: closeContextDrawer
            )
        case .allHosts, .unhealthy:
            HostRail(
                model: model,
                editorDraft: $editorDraft,
                isDrawer: isDrawer,
                workspaceFocus: $workspaceFocus,
                close: closeContextDrawer
            )
        case .snippets, .audit, .settings:
            EmptyView()
        }
    }

    private var sidebarExpandedBinding: Binding<Bool> {
        Binding(
            get: { sidebarExpanded },
            set: { sidebarExpanded = $0 }
        )
    }

    private func closeSidebarOverlay() {
        showingSidebarOverlay = false
    }

    private func collapseSidebarChrome() {
        showingSidebarOverlay = false
        sidebarExpanded = false
    }

    private func requestExpandedSidebar(width: CGFloat) {
        sidebarExpanded = true
        let resolved = SidebarChrome.resolve(
            width: width,
            sidebarExpanded: true
        )
        showingSidebarOverlay = resolved.requiresOverlayForLabels
    }

    private func sidebarOverlay(
        layout: WorkspaceLayoutMode,
        chrome: SidebarChrome
    ) -> some View {
        // Scrim + text-only flyout sit after the docked icon rail. The docked
        // rail keeps the fixed expand/collapse control so the pointer never moves.
        HStack(spacing: 0) {
            Color.clear
                .frame(width: chrome.dockedWidth)
                .allowsHitTesting(false)

            ZStack(alignment: .leading) {
                Button(action: closeSidebarOverlay) {
                    Color.black.opacity(0.55)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy("shell.sidebar.dismissOverlay"))
                .accessibilityIdentifier("workspace.sidebar.overlay.scrim")

                ApplicationSidebar(
                    model: model,
                    showingVault: $showingVault,
                    sidebarExpanded: sidebarExpandedBinding,
                    showsLabels: true,
                    isOverlayPresentation: true,
                    contextUsesDrawer: !layout.keepsContextNavigationVisible,
                    chromeIsExpanded: true,
                    iconRailWidth: chrome.iconWidth,
                    workspaceFocus: $workspaceFocus,
                    openContext: openContextDrawer,
                    requestExpand: {},
                    onCollapse: closeSidebarOverlay
                )
                .frame(width: chrome.labeledWidth)
                .background(theme.palette.sidebarBackground.color)
                .shadow(color: .black.opacity(0.35), radius: 24, x: 8)
            }
        }
        .accessibilityIdentifier("workspace.sidebar.overlay.container")
        .onExitCommand(perform: closeSidebarOverlay)
    }

    private func contextDrawer(
        layout: WorkspaceLayoutMode,
        chrome: SidebarChrome
    ) -> some View {
        ZStack(alignment: .leading) {
            Button(action: closeContextDrawer) {
                Color.black.opacity(0.55)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy("shell.closeNavigationDrawer"))
            .accessibilityIdentifier("workspace.context-drawer.scrim")
            .padding(.leading, chrome.dockedWidth)

            contextNavigation(layout: layout, isDrawer: true)
                .frame(width: min(layout.railWidth, 340))
                .background(theme.palette.railBackground.color)
                .shadow(color: .black.opacity(0.35), radius: 24, x: 8)
                .offset(x: chrome.dockedWidth)
        }
        .accessibilityIdentifier("workspace.context-drawer")
        .onExitCommand(perform: closeContextDrawer)
    }

    private func detail(layout: WorkspaceLayoutMode) -> AnyView {
        switch workspaceState.destination {
        case .localRuntime:
            return AnyView(
                LocalRuntimeView(
                    model: model,
                    section: runtimeSection,
                    visualFixture: visualFixture
                )
            )
        case .snippets:
            return AnyView(CommandSnippetLibraryView(model: model))
        case .audit:
            return AnyView(AuditLogView(model: model))
        case .settings:
            return AnyView(
                SettingsView(
                    model: model,
                    showingVault: $showingVault,
                    initialSection: visualFixture.toolsState.settingsSection
                )
            )
        case .allHosts, .unhealthy:
            return hostDetail(layout: layout)
        }
    }

    private func hostDetail(layout: WorkspaceLayoutMode) -> AnyView {
        guard let host = model.selectedHost else {
            return emptyHostDetail(layout: layout)
        }
        let compact = layout == .narrow || layout == .compact
        let openRail: (() -> Void)? = layout == .narrow
            ? { openContextDrawer() }
            : nil
        let edit: () -> Void = {
            editorDraft = HostDraft(
                host: host,
                reference: model.credentialReference(for: host)
            )
        }
        let delete: () -> Void = {
            deleteCredential = false
            showingDelete = true
        }
        return AnyView(
            HostDetailView(
                model: model,
                host: host,
                compactHeader: compact,
                openHostRail: openRail,
                editAction: edit,
                deleteAction: delete
            )
        )
    }

    private func emptyHostDetail(layout: WorkspaceLayoutMode) -> AnyView {
        let narrow = layout == .narrow
        let action: (() -> Void)? = narrow ? { openContextDrawer() } : nil
        return AnyView(
            CapsuleEmptyState(
                symbol: "server.rack",
                title: copy("shell.host.select.title"),
                detail: copy("shell.host.select.detail"),
                actionTitle: narrow ? copy("shell.host.select.show") : nil,
                action: action
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.palette.mainBackground.color)
        )
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
