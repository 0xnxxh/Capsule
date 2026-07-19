import SwiftUI

enum CapsuleStatusKind: CaseIterable {
    case healthy
    case warning
    case danger
    case info
    case neutral
}

struct StatusPill: View {
    @Environment(\.capsuleTheme) private var theme
    let text: String
    let kind: CapsuleStatusKind

    var body: some View {
        HStack(spacing: CapsuleSpacing.xs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(CapsuleTypography.caption)
        }
        .foregroundStyle(theme.palette.primaryText.color)
        .padding(.horizontal, CapsuleSpacing.xs)
        .frame(minHeight: 24)
        .background(
            color.opacity(0.12),
            in: Capsule()
        )
        .overlay { Capsule().stroke(color.opacity(0.5)) }
    }

    private var color: Color {
        switch kind {
        case .healthy: theme.palette.accent.color
        case .warning: theme.palette.warning.color
        case .danger: theme.palette.danger.color
        case .info: theme.palette.info.color
        case .neutral: theme.palette.secondaryText.color
        }
    }
}

struct SurfacePanel<Content: View>: View {
    @Environment(\.capsuleTheme) private var theme
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    init(
        padding: CGFloat = CapsuleSpacing.md,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .background(
                theme.palette.panelBackground.color,
                in: RoundedRectangle(cornerRadius: CapsuleRadius.panel)
            )
            .overlay {
                RoundedRectangle(cornerRadius: CapsuleRadius.panel)
                    .stroke(theme.palette.subtleBorder.color)
            }
    }
}

struct CapsuleSectionHeader<Action: View>: View {
    @Environment(\.capsuleTheme) private var theme
    let title: String
    let detail: String?
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(title)
                    .font(CapsuleTypography.sectionTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                if let detail {
                    Text(detail)
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
            }
            Spacer(minLength: CapsuleSpacing.sm)
            action()
        }
    }
}

extension CapsuleSectionHeader where Action == EmptyView {
    init(title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
        action = { EmptyView() }
    }
}

struct CapsuleEmptyState: View {
    @Environment(\.capsuleTheme) private var theme
    let symbol: String
    let title: String
    let detail: String
    let actionTitle: String?
    let action: (() -> Void)?

    var body: some View {
        VStack(spacing: CapsuleSpacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 28))
                .foregroundStyle(theme.palette.secondaryText.color)
            Text(title)
                .font(CapsuleTypography.sectionTitle)
                .foregroundStyle(theme.palette.primaryText.color)
            Text(detail)
                .font(CapsuleTypography.body)
                .foregroundStyle(theme.palette.secondaryText.color)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.capsuleSecondary)
            }
        }
        .frame(maxWidth: 420)
        .padding(CapsuleSpacing.xl)
    }
}

struct FailurePanel: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let category: String
    let summary: String
    let evidence: String?
    let recovery: String?
    let retry: (() -> Void)?

    var body: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                Label(category, systemImage: "exclamationmark.triangle.fill")
                    .font(CapsuleTypography.sectionTitle)
                    .foregroundStyle(theme.palette.danger.color)
                Text(summary)
                    .font(CapsuleTypography.body)
                    .foregroundStyle(theme.palette.primaryText.color)
                if let evidence {
                    Text(evidence)
                        .font(CapsuleTypography.mono)
                        .foregroundStyle(theme.palette.secondaryText.color)
                        .textSelection(.enabled)
                }
                if let recovery {
                    Text(recovery)
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
                if let retry {
                    Button(
                        CapsuleCopy.localized("common.retry", locale: locale),
                        action: retry
                    )
                        .buttonStyle(.capsuleSecondary)
                }
            }
        }
    }
}

struct CapsuleDataTable<Row: Identifiable, Header: View, RowContent: View>: View
where Row.ID: Hashable {
    @Environment(\.capsuleTheme) private var theme

    let rows: [Row]
    @Binding var selection: Row.ID?
    let minimumWidth: CGFloat
    let axes: Axis.Set
    @ViewBuilder let header: () -> Header
    @ViewBuilder let rowContent: (Row) -> RowContent

    init(
        rows: [Row],
        selection: Binding<Row.ID?>,
        minimumWidth: CGFloat = 640,
        axes: Axis.Set = .horizontal,
        @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder rowContent: @escaping (Row) -> RowContent
    ) {
        self.rows = rows
        _selection = selection
        self.minimumWidth = minimumWidth
        self.axes = axes
        self.header = header
        self.rowContent = rowContent
    }

    var body: some View {
        ScrollView(axes) {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(rows) { row in
                        Button {
                            selection = row.id
                        } label: {
                            rowContent(row)
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: CapsuleSize.tableRowHeight,
                                    alignment: .leading
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(
                            selection == row.id
                                ? theme.palette.selection.color
                                : .clear
                        )
                        .accessibilityAddTraits(
                            selection == row.id ? .isSelected : []
                        )
                        Divider().overlay(theme.palette.subtleBorder.color)
                    }
                } header: {
                    header()
                        .frame(
                            minHeight: CapsuleSize.tableRowHeight,
                            alignment: .leading
                        )
                        .background(theme.palette.raisedBackground.color)
                        .overlay(alignment: .bottom) {
                            Divider().overlay(theme.palette.defaultBorder.color)
                        }
                }
            }
            .frame(minWidth: minimumWidth)
        }
        .defaultScrollAnchor(.topLeading)
        .background(theme.palette.panelBackground.color)
        .clipShape(RoundedRectangle(cornerRadius: CapsuleRadius.panel))
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.panel)
                .stroke(theme.palette.subtleBorder.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
        .onMoveCommand { direction in
            moveSelection(direction)
        }
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        guard !rows.isEmpty,
              direction == .up || direction == .down else { return }
        let currentIndex = selection.flatMap { selected in
            rows.firstIndex { $0.id == selected }
        }
        let nextIndex: Int
        if let currentIndex {
            let delta = direction == .down ? 1 : -1
            nextIndex = min(rows.count - 1, max(0, currentIndex + delta))
        } else {
            nextIndex = direction == .down ? 0 : rows.count - 1
        }
        selection = rows[nextIndex].id
    }
}

struct CapsuleTableHeaderCell: View {
    @Environment(\.capsuleTheme) private var theme
    let text: String
    let width: CGFloat

    var body: some View {
        Text(text)
            .font(CapsuleTypography.label)
            .foregroundStyle(theme.palette.secondaryText.color)
            .frame(width: width, alignment: .leading)
    }
}

struct CapsuleTableValueCell: View {
    @Environment(\.capsuleTheme) private var theme
    let text: String
    let width: CGFloat
    var monospaced = false
    var lineLimit = 1
    var showsHelp = false
    var selectable = false

    @ViewBuilder
    var body: some View {
        if selectable && showsHelp {
            content
                .help(text)
                .textSelection(.enabled)
                .frame(width: width, alignment: .leading)
        } else if selectable {
            content
                .textSelection(.enabled)
                .frame(width: width, alignment: .leading)
        } else if showsHelp {
            content
                .help(text)
                .frame(width: width, alignment: .leading)
        } else {
            content.frame(width: width, alignment: .leading)
        }
    }

    private var content: some View {
        Text(text)
            .font(monospaced ? CapsuleTypography.mono : CapsuleTypography.body)
            .foregroundStyle(theme.palette.primaryText.color)
            .lineLimit(lineLimit)
    }
}

struct ResourceInspector<Content: View, Actions: View>: View {
    @Environment(\.capsuleTheme) private var theme
    let title: String
    let identity: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(title)
                    .font(CapsuleTypography.sectionTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                Text(identity)
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.secondaryText.color)
                    .textSelection(.enabled)
            }
            .padding(CapsuleSpacing.md)
            Divider().overlay(theme.palette.subtleBorder.color)
            ScrollView {
                content()
                    .padding(CapsuleSpacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().overlay(theme.palette.subtleBorder.color)
            actions()
                .padding(CapsuleSpacing.md)
        }
        .background(theme.palette.panelBackground.color)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(theme.palette.defaultBorder.color)
                .frame(width: 1)
        }
    }
}

struct CapsuleModal<Header: View, Body: View, Footer: View>: View {
    @Environment(\.capsuleTheme) private var theme
    @ViewBuilder let header: () -> Header
    @ViewBuilder let bodyContent: () -> Body
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            header()
                .padding(CapsuleSpacing.lg)
            Divider().overlay(theme.palette.subtleBorder.color)
            ScrollView {
                bodyContent()
                    .padding(CapsuleSpacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().overlay(theme.palette.subtleBorder.color)
            footer()
                .padding(CapsuleSpacing.md)
        }
        .background(theme.palette.mainBackground.color)
        .clipShape(RoundedRectangle(cornerRadius: CapsuleRadius.overlay))
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.overlay)
                .stroke(theme.palette.defaultBorder.color)
        }
    }
}

extension View {
    func capsuleSheet(
        width: CGFloat,
        minHeight: CGFloat,
        idealHeight: CGFloat
    ) -> some View {
        frame(
            minWidth: width,
            idealWidth: width,
            maxWidth: width,
            minHeight: minHeight,
            idealHeight: idealHeight,
            maxHeight: .infinity
        )
        .presentationSizing(
            .fitted
                .fitted(horizontal: false, vertical: true)
                .sticky(horizontal: false, vertical: true)
        )
        .background {
            CapsuleSheetWindowConfigurator(
                width: width,
                minHeight: minHeight
            )
            .frame(width: 0, height: 0)
        }
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: CapsuleSpacing.lg)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents(true)
        }
    }
}

struct CapsuleModalScrim<Content: View>: View {
    @Environment(\.capsuleTheme) private var theme
    let opacity: Double
    let identifier: String
    @ViewBuilder let content: () -> Content

    init(
        opacity: Double = 0.72,
        identifier: String,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.opacity = opacity
        self.identifier = identifier
        self.content = content
    }

    var body: some View {
        ZStack {
            theme.palette.appBackground.color.opacity(opacity)
                .ignoresSafeArea()
            content()
                .shadow(radius: 22)
                .padding(CapsuleSpacing.lg)
        }
        .accessibilityIdentifier(identifier)
    }
}

struct CapsuleMessageModal: View {
    @Environment(\.capsuleTheme) private var theme
    let symbol: String
    let title: String
    let detail: String
    let confirmTitle: String
    let confirmRole: CapsuleButtonRole
    let cancelTitle: String?
    let confirm: () -> Void
    let cancel: () -> Void
    @FocusState private var confirmFocused: Bool

    var body: some View {
        CapsuleModal {
            HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(iconColor)
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    Text(title)
                        .font(CapsuleTypography.pageTitle)
                        .foregroundStyle(theme.palette.primaryText.color)
                }
                Spacer()
            }
        } bodyContent: {
            Text(detail)
                .font(CapsuleTypography.body)
                .foregroundStyle(theme.palette.secondaryText.color)
                .frame(maxWidth: .infinity, alignment: .leading)
        } footer: {
            HStack(spacing: CapsuleSpacing.sm) {
                if let cancelTitle {
                    Button(cancelTitle, action: cancel)
                        .buttonStyle(.capsuleSecondary)
                        .keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button(confirmTitle, action: confirm)
                    .buttonStyle(buttonStyle)
                    .keyboardShortcut(.defaultAction)
                    .focused($confirmFocused)
            }
        }
        .frame(width: 520)
        .onAppear { confirmFocused = true }
        .onExitCommand(perform: cancel)
    }

    private var iconColor: Color {
        switch confirmRole {
        case .danger: theme.palette.danger.color
        case .primary: theme.palette.accent.color
        case .secondary: theme.palette.info.color
        }
    }

    private var buttonStyle: CapsuleButtonStyle {
        switch confirmRole {
        case .primary: .capsulePrimary
        case .secondary: .capsuleSecondary
        case .danger: .capsuleDanger
        }
    }
}

private struct CapsuleErrorOverlay: ViewModifier {
    @Environment(\.locale) private var locale
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if let message {
                    CapsuleNoticeBanner(
                        severity: .error,
                        title: CapsuleCopy.localized(
                            "security.error.title",
                            locale: locale
                        ),
                        message: message,
                        dismissLabel: CapsuleCopy.localized(
                            "common.close",
                            locale: locale
                        ),
                        dismiss: { self.message = nil }
                    )
                    .padding(CapsuleSpacing.md)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.16), value: message)
    }
}

enum CapsuleNoticeSeverity {
    case info
    case warning
    case error
}

struct CapsuleNoticeBanner: View {
    @Environment(\.capsuleTheme) private var theme
    let severity: CapsuleNoticeSeverity
    let title: String
    let message: String
    let dismissLabel: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: CapsuleSpacing.sm) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(title).font(CapsuleTypography.label)
                Text(message)
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
            Spacer(minLength: CapsuleSpacing.sm)
            CapsuleIconButton(
                symbol: "xmark",
                label: dismissLabel,
                help: dismissLabel,
                identifier: "feature.notice.dismiss",
                action: dismiss
            )
        }
        .padding(CapsuleSpacing.sm)
        .frame(width: 380, alignment: .leading)
        .background(theme.palette.raisedBackground.color)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(color.opacity(0.5), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(radius: 8, y: 3)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("feature.notice")
    }

    private var symbol: String {
        switch severity {
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch severity {
        case .info: theme.palette.info.color
        case .warning: theme.palette.warning.color
        case .error: theme.palette.danger.color
        }
    }
}

extension View {
    func capsuleErrorOverlay(message: Binding<String?>) -> some View {
        modifier(CapsuleErrorOverlay(message: message))
    }
}

struct ReviewToggle: View {
    @Binding var isConfirmed: Bool
    let requestID: UUID
    let label: String
    @State private var confirmedRequestID: UUID?

    var body: some View {
        CapsuleToggle(isOn: confirmation, label: label, detail: nil)
            .onChange(of: requestID) { _, _ in
                isConfirmed = false
                confirmedRequestID = nil
            }
    }

    private var confirmation: Binding<Bool> {
        Binding(
            get: { isConfirmed && confirmedRequestID == requestID },
            set: { value in
                isConfirmed = value
                confirmedRequestID = value ? requestID : nil
            }
        )
    }
}

struct CapsuleToast: View {
    @Environment(\.capsuleTheme) private var theme
    let message: String
    let kind: CapsuleStatusKind

    var body: some View {
        HStack(spacing: CapsuleSpacing.xs) {
            Image(systemName: kind == .danger ? "exclamationmark.circle" : "checkmark.circle")
            Text(message).font(CapsuleTypography.body)
        }
        .foregroundStyle(theme.palette.primaryText.color)
        .padding(.horizontal, CapsuleSpacing.md)
        .frame(minHeight: CapsuleSize.controlHeight)
        .background(
            theme.palette.panelBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.panel)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.panel)
                .stroke(theme.palette.defaultBorder.color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
