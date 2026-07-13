import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var editorDraft: HostDraft?
    @State private var showingVault = false
    @State private var showingDelete = false
    @State private var deleteCredential = false
    @State private var showingContextDrawer = false
    @State private var runtimeSection = LocalRuntimeSection.dashboard
    let visualFixture: VisualUIFixtureConfiguration

    init(
        model: AppModel,
        visualFixture: VisualUIFixtureConfiguration = .current
    ) {
        self.model = model
        self.visualFixture = visualFixture
    }
    @FocusState private var workspaceFocus: WorkspaceFocus?

    var body: some View {
        GeometryReader { geometry in
            let layout = WorkspaceLayoutMode(width: geometry.size.width)
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ApplicationSidebar(
                        model: model,
                        showingVault: $showingVault,
                        layout: layout,
                        workspaceFocus: $workspaceFocus,
                        openContext: openContextDrawer
                    )
                    .frame(width: layout.sidebarWidth)

                    if layout.keepsContextNavigationVisible,
                       showsContextNavigation {
                        contextNavigation(layout: layout, isDrawer: false)
                            .frame(width: layout.railWidth)
                    }

                    detail(layout: layout)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityHidden(
                    showingContextDrawer
                        && !layout.keepsContextNavigationVisible
                )

                if showingContextDrawer && !layout.keepsContextNavigationVisible {
                    contextDrawer(layout: layout)
                }
            }
            .background(theme.palette.appBackground.color)
            .onChange(of: layout) { _, newLayout in
                if newLayout.keepsContextNavigationVisible {
                    showingContextDrawer = false
                }
            }
            .onChange(of: model.destination) { _, destination in
                if destination != .localRuntime {
                    runtimeSection = .dashboard
                }
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .onAppear {
            guard visualFixture.kind == .localRuntime else { return }
            runtimeSection = .containers
        }
        .onChange(of: model.shellCommand) { _, command in
            guard command == .focusHostSearch,
                  model.destination == .allHosts
                    || model.destination == .unhealthy else {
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
        }
        .sheet(isPresented: $showingVault) {
            VaultSheet(model: model)
        }
        .sheet(item: Binding(
            get: {
                guard model.pendingTrust?.terminalRequest == nil else {
                    return nil
                }
                return model.pendingTrust
            },
            set: { model.pendingTrust = $0 }
        )) { trust in
            KnownHostSheet(model: model, trust: trust)
        }
        .sheet(
            isPresented: Binding(
                get: { model.terminalPresentation != nil },
                set: {
                    if !$0, model.terminalPresentation?.isTerminal == true {
                        Task { await model.dismissTerminal() }
                    } else if !$0 {
                        Task { await model.abortPendingTerminal() }
                    }
                }
            )
        ) {
            TerminalView(model: model)
                .interactiveDismissDisabled(
                    model.terminalPresentation?.isTerminal != true
                )
        }
        .sheet(
            isPresented: Binding(
                get: {
                    guard case .terminal = model.pendingPassphrase else {
                        return model.pendingPassphrase != nil
                    }
                    return false
                },
                set: { if !$0 { model.pendingPassphrase = nil } }
            )
        ) {
            PassphraseSheet(model: model)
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
            .frame(width: 560, height: 300)
        }
        .overlay {
            if let blocker = model.startupBlocker {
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
            } else if !model.isReady {
                SurfacePanel {
                    ProgressView(copy("shell.startup.loading"))
                }
            }
        }
        .capsuleErrorOverlay(message: $model.alertMessage)
    }

    private var showsContextNavigation: Bool {
        switch model.destination {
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
            workspaceFocus = model.destination == .localRuntime
                ? .localRuntimeContext
                : .hostsContext
        }
    }

    @ViewBuilder
    private func contextNavigation(
        layout: WorkspaceLayoutMode,
        isDrawer: Bool
    ) -> some View {
        switch model.destination {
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

    private func contextDrawer(layout: WorkspaceLayoutMode) -> some View {
        ZStack(alignment: .leading) {
            Button(action: closeContextDrawer) {
                Color.black.opacity(0.55)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy("shell.closeNavigationDrawer"))
            .accessibilityIdentifier("workspace.context-drawer.scrim")
            .padding(.leading, layout.sidebarWidth)

            contextNavigation(layout: layout, isDrawer: true)
                .frame(width: min(layout.railWidth, 340))
                .background(theme.palette.railBackground.color)
                .shadow(color: .black.opacity(0.35), radius: 24, x: 8)
                .offset(x: layout.sidebarWidth)
        }
        .accessibilityIdentifier("workspace.context-drawer")
        .onExitCommand(perform: closeContextDrawer)
    }

    private func detail(layout: WorkspaceLayoutMode) -> AnyView {
        switch model.destination {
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
