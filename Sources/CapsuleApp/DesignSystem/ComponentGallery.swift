import SwiftUI

struct ComponentGallery: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var text = ""
    @State private var appearance = AppearanceMode.system
    @State private var toggle = true
    @State private var confirmed = false
    @State private var selectedOption = AppearanceMode.system
    @State private var selectedRow: GalleryRow.ID?

    private let rows = [
        GalleryRow(id: 1, name: "web-01", stateKey: "status.healthy"),
        GalleryRow(id: 2, name: "db-01", stateKey: "status.stale")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                CapsuleSectionHeader(
                    title: copy("gallery.title"),
                    detail: copy("gallery.detail")
                )
                controls
                statuses
                stateSurfaces
            }
            .padding(CapsuleSpacing.lg)
        }
        .background(theme.palette.mainBackground.color)
        .accessibilityIdentifier("design-system.gallery")
    }

    private var controls: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                HStack {
                    Button(copy("common.save")) {}
                        .buttonStyle(.capsulePrimary)
                    Button(copy("common.cancel")) {}
                        .buttonStyle(.capsuleSecondary)
                    Button(copy("common.delete")) {}
                        .buttonStyle(.capsuleDanger)
                    CapsuleIconButton(
                        symbol: "ellipsis",
                        label: copy("common.more"),
                        help: copy("common.more.help"),
                        identifier: "gallery.more",
                        action: {}
                    )
                }
                CapsuleField(
                    label: copy("gallery.field.label"),
                    hint: copy("gallery.field.hint"),
                    error: nil
                ) {
                    TextField(copy("gallery.field.placeholder"), text: $text)
                }
                CapsuleSegmentedControl(selection: $appearance) {
                    appearanceLabel($0)
                }
                CapsuleSelectField(
                    label: copy("gallery.select.label"),
                    selection: $selectedOption,
                    options: AppearanceMode.allCases,
                    optionLabel: appearanceLabel
                )
                CapsuleToggle(
                    isOn: $toggle,
                    label: copy("gallery.toggle.label"),
                    detail: copy("gallery.toggle.detail")
                )
                ReviewToggle(
                    isConfirmed: $confirmed,
                    requestID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                    label: copy("gallery.review.label")
                )
            }
        }
    }

    private var statuses: some View {
        HStack {
            StatusPill(text: copy("status.healthy"), kind: .healthy)
            StatusPill(text: copy("status.stale"), kind: .warning)
            StatusPill(text: copy("status.failure"), kind: .danger)
            StatusPill(text: copy("status.info"), kind: .info)
        }
    }

    private var stateSurfaces: some View {
        VStack(spacing: CapsuleSpacing.md) {
            CapsuleDataTable(
                rows: rows,
                selection: $selectedRow,
                minimumWidth: 440
            ) {
                HStack {
                    Text(copy("gallery.table.name"))
                    Spacer()
                    Text(copy("gallery.table.state"))
                }
                .font(CapsuleTypography.label)
                .padding(.horizontal, CapsuleSpacing.sm)
            } rowContent: { row in
                HStack {
                    Text(row.name).font(CapsuleTypography.mono)
                    Spacer()
                    Text(copy(row.stateKey)).font(CapsuleTypography.body)
                }
                .padding(.horizontal, CapsuleSpacing.sm)
            }
            ResourceInspector(
                title: copy("gallery.inspector.title"),
                identity: "web-01"
            ) {
                Text(copy("gallery.inspector.detail"))
                    .font(CapsuleTypography.body)
            } actions: {
                Button(copy("common.save")) {}
                    .buttonStyle(.capsulePrimary)
            }
            .frame(height: 180)
            CapsuleEmptyState(
                symbol: "tray",
                title: copy("gallery.empty.title"),
                detail: copy("gallery.empty.detail"),
                actionTitle: copy("gallery.empty.action"),
                action: {}
            )
            FailurePanel(
                category: copy("gallery.failure.category"),
                summary: copy("gallery.failure.summary"),
                evidence: copy("gallery.failure.evidence"),
                recovery: copy("gallery.failure.recovery"),
                retry: {}
            )
            CapsuleToast(message: copy("gallery.toast"), kind: .healthy)
            CapsuleModal {
                Text(copy("gallery.modal.title"))
                    .font(CapsuleTypography.sectionTitle)
            } bodyContent: {
                Text(copy("gallery.modal.detail"))
                    .font(CapsuleTypography.body)
            } footer: {
                HStack {
                    Spacer()
                    Button(copy("common.cancel")) {}
                        .buttonStyle(.capsuleSecondary)
                    Button(copy("common.save")) {}
                        .buttonStyle(.capsulePrimary)
                }
            }
            .frame(height: 230)
        }
    }

    private func appearanceLabel(_ value: AppearanceMode) -> String {
        switch value {
        case .system: copy("appearance.system")
        case .light: copy("appearance.light")
        case .dark: copy("appearance.dark")
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct GalleryRow: Identifiable {
    let id: Int
    let name: String
    let stateKey: String
}
