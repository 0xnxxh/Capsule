import SwiftUI

struct ApplicationSidebar: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Binding var showingVault: Bool
    let layout: WorkspaceLayoutMode
    let workspaceFocus: FocusState<WorkspaceFocus?>.Binding
    let openContext: () -> Void

    var body: some View {
        VStack(spacing: CapsuleSpacing.sm) {
            identity
            Divider().overlay(theme.palette.subtleBorder.color)
            destinationButton(
                titleKey: "shell.app.hosts",
                symbol: "server.rack",
                destination: .allHosts
            )
            destinationButton(
                titleKey: "shell.app.localRuntime",
                symbol: "shippingbox",
                destination: .localRuntime
            )
            destinationButton(
                titleKey: "shell.app.commandSnippets",
                symbol: "chevron.left.forwardslash.chevron.right",
                destination: .snippets
            )
            destinationButton(
                titleKey: "shell.app.audit",
                symbol: "list.clipboard",
                destination: .audit
            )
            destinationButton(
                titleKey: "settings.title",
                symbol: "gearshape",
                destination: .settings
            )
            Spacer(minLength: CapsuleSpacing.sm)
            vaultButton
        }
        .padding(layout.showsSidebarLabels ? CapsuleSpacing.md : CapsuleSpacing.xs)
        .frame(maxHeight: .infinity)
        .background(theme.palette.sidebarBackground.color)
        .accessibilityIdentifier("workspace.sidebar")
    }

    private var identity: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.palette.accent.color)
                .frame(width: 36, height: 36)
                .background(
                    theme.palette.raisedBackground.color,
                    in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
                )
            if layout.showsSidebarLabels {
                Text("Capsule")
                    .font(CapsuleTypography.sectionTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                Spacer()
            }
        }
    }

    private func destinationButton(
        titleKey: String,
        symbol: String,
        destination: AppModel.Destination
    ) -> some View {
        let title = copy(titleKey)
        let isSelected = destinationMatches(destination)
        return Button {
            if destinationMatches(destination),
               hasContextNavigation(destination),
               !layout.keepsContextNavigationVisible {
                openContext()
            } else {
                model.destination = destination
                if hasContextNavigation(destination),
                   !layout.keepsContextNavigationVisible {
                    openContext()
                }
            }
        } label: {
            HStack(spacing: CapsuleSpacing.sm) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 30, height: 34)
                if layout.showsSidebarLabels {
                    Text(title).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .font(CapsuleTypography.label)
            .foregroundStyle(
                isSelected
                    ? theme.palette.primaryText.color
                    : theme.palette.secondaryText.color
            )
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .background(
                isSelected
                    ? theme.palette.selection.color
                    : Color.clear,
                in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(theme.palette.accent.color)
                        .frame(width: 2, height: 24)
                }
            }
        }
        .buttonStyle(.plain)
        .focusable()
        .focused(workspaceFocus, equals: focusTarget(for: destination))
        .accessibilityLabel(title)
        .accessibilityIdentifier(
            "workspace.destination.\(destinationIdentifier(destination))"
        )
        .help(title)
    }

    private var vaultButton: some View {
        Button { showingVault = true } label: {
            HStack(spacing: CapsuleSpacing.sm) {
                Circle().fill(vaultColor).frame(width: 8, height: 8)
                if layout.showsSidebarLabels {
                    Text(vaultLabel)
                        .font(CapsuleTypography.caption)
                        .lineLimit(1)
                    Spacer()
                }
            }
            .foregroundStyle(theme.palette.secondaryText.color)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(vaultLabel)
        .accessibilityIdentifier("workspace.vault")
        .help(vaultLabel)
    }

    private func destinationMatches(_ destination: AppModel.Destination) -> Bool {
        if destination == .allHosts {
            return model.destination == .allHosts || model.destination == .unhealthy
        }
        return model.destination == destination
    }

    private func hasContextNavigation(
        _ destination: AppModel.Destination
    ) -> Bool {
        destination == .allHosts || destination == .localRuntime
    }

    private func destinationIdentifier(
        _ destination: AppModel.Destination
    ) -> String {
        switch destination {
        case .allHosts: "hosts"
        case .unhealthy: "unhealthy"
        case .localRuntime: "local-runtime"
        case .snippets: "snippets"
        case .audit: "audit"
        case .settings: "settings"
        }
    }

    private var vaultLabel: String {
        switch model.vaultState {
        case .missing: copy("shell.vault.missing")
        case .locked: copy("shell.vault.locked")
        case .unlocked: copy("shell.vault.unlocked")
        }
    }

    private func focusTarget(
        for destination: AppModel.Destination
    ) -> WorkspaceFocus? {
        switch destination {
        case .allHosts: .hostsContext
        case .localRuntime: .localRuntimeContext
        case .unhealthy, .snippets, .audit, .settings: nil
        }
    }

    private var vaultColor: Color {
        switch model.vaultState {
        case .missing: theme.palette.warning.color
        case .locked: theme.palette.secondaryText.color
        case .unlocked: theme.palette.accent.color
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
