import SwiftUI

enum WorkspaceLayoutMode: Equatable {
    case expansive
    case desktop
    case compact
    case narrow

    init(width: CGFloat) {
        switch width {
        case 1_440...: self = .expansive
        case 1_180..<1_440: self = .desktop
        case 961..<1_180: self = .compact
        default: self = .narrow
        }
    }

    var sidebarWidth: CGFloat {
        switch self {
        case .expansive, .desktop: 216
        case .compact: 68
        case .narrow: 58
        }
    }

    var railWidth: CGFloat {
        switch self {
        case .expansive: 304
        case .desktop: 276
        case .compact: 260
        case .narrow: 320
        }
    }

    var showsSidebarLabels: Bool {
        self == .expansive || self == .desktop
    }

    var keepsContextNavigationVisible: Bool {
        self != .narrow
    }
}
enum LocalRuntimeSection: String, CaseIterable, Hashable, Identifiable {
    case dashboard
    case containers
    case images
    case volumes
    case networks
    case registries
    case system
    case history
    case diagnostics

    var id: String { rawValue }

    var copyKey: String {
        switch self {
        case .dashboard: "shell.runtime.section.dashboard"
        case .containers: "shell.runtime.section.containers"
        case .images: "shell.runtime.section.images"
        case .volumes: "shell.runtime.section.volumes"
        case .networks: "shell.runtime.section.networks"
        case .registries: "shell.runtime.section.registries"
        case .system: "shell.runtime.section.system"
        case .history: "shell.runtime.section.history"
        case .diagnostics: "shell.runtime.section.diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.50percent"
        case .containers: "shippingbox"
        case .images: "square.stack.3d.up"
        case .volumes: "externaldrive"
        case .networks: "network"
        case .registries: "key"
        case .system: "switch.2"
        case .history: "clock.arrow.circlepath"
        case .diagnostics: "doc.badge.gearshape"
        }
    }
}

enum HostFilter: CaseIterable, Hashable {
    case allHosts
    case needsAttention
}

enum WorkspaceShellCommand {
    case focusHostSearch
}

enum WorkspaceFocus: Hashable {
    case hostsContext
    case localRuntimeContext
    case drawerClose
}

enum HostWorkspaceSection: String, CaseIterable, Identifiable {
    case overview
    case docker
    case commands
    case terminal
    case audit

    var id: String { rawValue }

    var copyKey: String {
        switch self {
        case .overview: "shell.host.section.overview"
        case .docker: "shell.host.section.docker"
        case .commands: "shell.host.section.commands"
        case .terminal: "shell.host.section.terminal"
        case .audit: "shell.host.section.audit"
        }
    }
}

/// Resolved Application Sidebar chrome for the current window width and the
/// persisted expand/collapse preference.
struct SidebarChrome: Equatable {
    /// Width of the always-docked sidebar strip.
    let dockedWidth: CGFloat
    /// Whether the docked strip shows labels.
    let showsDockedLabels: Bool
    /// Whether a labeled sidebar may only appear as a top-layer overlay.
    let requiresOverlayForLabels: Bool
    /// Icon-only strip width for the current breakpoint.
    let iconWidth: CGFloat
    /// Labeled strip width when docked or overlaid.
    let labeledWidth: CGFloat

    static func resolve(
        width: CGFloat,
        sidebarExpanded: Bool
    ) -> SidebarChrome {
        let mode = WorkspaceLayoutMode(width: width)
        let iconWidth: CGFloat
        switch mode {
        case .expansive, .desktop, .compact: iconWidth = 68
        case .narrow: iconWidth = 58
        }
        let labeledWidth: CGFloat = 216
        // Narrow windows cannot spare a persistent labeled rail without crushing
        // the work surface; expanded chrome becomes an overlay instead.
        let requiresOverlay = mode == .narrow
        if sidebarExpanded && !requiresOverlay {
            return SidebarChrome(
                dockedWidth: labeledWidth,
                showsDockedLabels: true,
                requiresOverlayForLabels: false,
                iconWidth: iconWidth,
                labeledWidth: labeledWidth
            )
        }
        return SidebarChrome(
            dockedWidth: iconWidth,
            showsDockedLabels: false,
            requiresOverlayForLabels: requiresOverlay,
            iconWidth: iconWidth,
            labeledWidth: labeledWidth
        )
    }
}
