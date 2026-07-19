import SwiftUI

struct ApplicationSidebar: View {
    @Bindable var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Binding var showingVault: Bool
    @Binding var sidebarExpanded: Bool
    /// Docked labeled chrome or labeled overlay flyout.
    let showsLabels: Bool
    /// True when this instance is the narrow labeled flyout.
    let isOverlayPresentation: Bool
    /// True when Hosts / Local Runtime context navigation uses a drawer.
    let contextUsesDrawer: Bool
    /// Whether chrome is currently expanded (docked labels or open overlay).
    /// Drives the fixed toggle: same control expands and collapses.
    let chromeIsExpanded: Bool
    /// Width of the docked icon rail at the current breakpoint.
    let iconRailWidth: CGFloat
    let workspaceFocus: FocusState<WorkspaceFocus?>.Binding
    let openContext: () -> Void
    let requestExpand: () -> Void
    var onCollapse: (() -> Void)? = nil

    private var iconGlyphWidth: CGFloat { 36 }
    /// Shared by docked rail + labeled flyout so rows stay level in narrow overlay.
    private var chromeRowHeight: CGFloat { CapsuleSize.navigationRowHeight }
    private var chromeHeaderHeight: CGFloat { 36 }
    private var chromeVerticalPadding: CGFloat { CapsuleSpacing.xs }
    private var chromeItemSpacing: CGFloat { CapsuleSpacing.sm }

    var body: some View {
        VStack(spacing: chromeItemSpacing) {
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
        .padding(
            .horizontal,
            isOverlayPresentation ? CapsuleSpacing.sm : 0
        )
        // Keep the same vertical rhythm for docked icon rail and labeled flyout.
        .padding(.vertical, chromeVerticalPadding)
        .frame(maxHeight: .infinity)
        .background(theme.palette.sidebarBackground.color)
        .accessibilityIdentifier(
            isOverlayPresentation
                ? "workspace.sidebar.overlay"
                : "workspace.sidebar"
        )
    }

    private var identity: some View {
        Group {
            if isOverlayPresentation {
                Color.clear
            } else {
                sidebarToggleButton
                    .frame(width: iconRailWidth, height: chromeHeaderHeight)
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: chromeHeaderHeight,
            maxHeight: chromeHeaderHeight,
            alignment: .leading
        )
    }

    private var sidebarToggleButton: some View {
        let title = chromeIsExpanded
            ? copy("shell.sidebar.collapse")
            : copy("shell.sidebar.expand")
        return Button(action: toggleSidebar) {
            CapsuleBrandMark()
                .frame(width: iconGlyphWidth, height: chromeHeaderHeight)
                .contentShape(
                    RoundedRectangle(cornerRadius: CapsuleRadius.control)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.palette.primaryText.color)
        .background(
            theme.palette.raisedBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
                .stroke(
                    chromeIsExpanded
                        ? theme.palette.accent.color
                        : theme.palette.defaultBorder.color
                )
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(
            chromeIsExpanded
                ? "workspace.sidebar.collapse"
                : "workspace.sidebar.expand"
        )
        .help(title)
    }

    private func toggleSidebar() {
        if chromeIsExpanded {
            onCollapse?()
            sidebarExpanded = false
        } else {
            requestExpand()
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
            selectDestination(destination)
        } label: {
            HStack(spacing: CapsuleSpacing.sm) {
                if isOverlayPresentation {
                    // Flyout is text-first; icons stay on the docked rail only.
                    Text(title).lineLimit(1)
                    Spacer(minLength: 0)
                } else if showsLabels {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: iconRailWidth, height: chromeRowHeight)
                    Text(title).lineLimit(1)
                    Spacer(minLength: 0)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: iconRailWidth, height: chromeRowHeight)
                }
            }
            .font(CapsuleTypography.label)
            .foregroundStyle(
                isSelected
                    ? theme.palette.primaryText.color
                    : theme.palette.secondaryText.color
            )
            .padding(
                .horizontal,
                isOverlayPresentation ? CapsuleSpacing.md : 0
            )
            .frame(
                maxWidth: .infinity,
                minHeight: chromeRowHeight,
                maxHeight: chromeRowHeight,
                alignment: showsLabels || isOverlayPresentation ? .leading : .center
            )
            .background {
                RoundedRectangle(cornerRadius: CapsuleRadius.control)
                    .fill(
                        isSelected
                            ? theme.palette.selection.color
                            : Color.clear
                    )
                    .padding(.horizontal, CapsuleSpacing.xs)
            }
            .overlay(alignment: .leading) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(theme.palette.accent.color)
                        .frame(width: 2, height: chromeRowHeight - 16)
                        .padding(.leading, CapsuleSpacing.xs)
                }
            }
            .contentShape(
                RoundedRectangle(cornerRadius: CapsuleRadius.control)
            )
        }
        .buttonStyle(.plain)
        .focusable()
        .focused(workspaceFocus, equals: focusTarget(for: destination))
        .focusEffectDisabled()
        .accessibilityLabel(title)
        .accessibilityIdentifier(
            "workspace.destination.\(destinationIdentifier(destination))"
        )
        .help(title)
    }

    private func selectDestination(_ destination: AppModel.Destination) {
        if isOverlayPresentation {
            onCollapse?()
        }
        if destinationMatches(destination),
           hasContextNavigation(destination),
           contextUsesDrawer {
            openContext()
            return
        }
        CapsulePerformanceDiagnostics.interaction(.workspaceNavigation)
        model.destination = destination
        if hasContextNavigation(destination), contextUsesDrawer {
            openContext()
        }
    }

    private var vaultButton: some View {
        Button { showingVault = true } label: {
            HStack(spacing: CapsuleSpacing.sm) {
                if isOverlayPresentation {
                    Circle().fill(vaultColor).frame(width: 8, height: 8)
                    Text(vaultLabel)
                        .font(CapsuleTypography.caption)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                } else if showsLabels {
                    Circle()
                        .fill(vaultColor)
                        .frame(width: 8, height: 8)
                        .frame(width: iconRailWidth)
                    Text(vaultLabel)
                        .font(CapsuleTypography.caption)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                } else {
                    Circle()
                        .fill(vaultColor)
                        .frame(width: 8, height: 8)
                        .frame(width: iconRailWidth, height: chromeRowHeight)
                }
            }
            .foregroundStyle(theme.palette.secondaryText.color)
            .padding(
                .horizontal,
                isOverlayPresentation ? CapsuleSpacing.md : 0
            )
            .frame(
                maxWidth: .infinity,
                minHeight: chromeRowHeight,
                maxHeight: chromeRowHeight,
                alignment: showsLabels || isOverlayPresentation ? .leading : .center
            )
            .contentShape(Rectangle())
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
