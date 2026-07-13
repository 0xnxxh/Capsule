import SwiftUI

struct LocalRuntimeNavigation: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Binding var selection: LocalRuntimeSection
    let isDrawer: Bool
    let workspaceFocus: FocusState<WorkspaceFocus?>.Binding
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    Text(copy("shell.runtime.eyebrow"))
                        .font(CapsuleTypography.metadata.weight(.semibold))
                        .foregroundStyle(theme.palette.tertiaryText.color)
                    Text(copy("shell.app.localRuntime"))
                        .font(CapsuleTypography.sectionTitle)
                    Text(serviceLabel)
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
                Spacer()
                if isDrawer {
                    CapsuleIconButton(
                        symbol: "xmark",
                        label: copy("shell.runtime.close"),
                        help: copy("shell.runtime.close"),
                        identifier: "workspace.runtime-navigation.close",
                        action: close
                    )
                    .focusable()
                    .focused(workspaceFocus, equals: .drawerClose)
                }
            }
            .padding(CapsuleSpacing.md)
            Divider().overlay(theme.palette.subtleBorder.color)
            ScrollView {
                VStack(spacing: CapsuleSpacing.xxs) {
                    ForEach(LocalRuntimeSection.allCases) { section in
                        Button {
                            selection = section
                            if isDrawer { close() }
                        } label: {
                            HStack(spacing: CapsuleSpacing.sm) {
                                Image(systemName: section.symbol).frame(width: 22)
                                Text(copy(section.copyKey))
                                Spacer()
                            }
                            .font(CapsuleTypography.label)
                            .foregroundStyle(
                                selection == section
                                    ? theme.palette.primaryText.color
                                    : theme.palette.secondaryText.color
                            )
                            .padding(.horizontal, CapsuleSpacing.sm)
                            .frame(minHeight: 40)
                            .background(
                                selection == section
                                    ? theme.palette.selection.color
                                    : Color.clear,
                                in: RoundedRectangle(
                                    cornerRadius: CapsuleRadius.control
                                )
                            )
                            .contentShape(
                                RoundedRectangle(
                                    cornerRadius: CapsuleRadius.control
                                )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(
                            "workspace.runtime-section.\(section.id)"
                        )
                    }
                }
                .padding(CapsuleSpacing.sm)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.palette.primaryText.color)
        .background(theme.palette.railBackground.color)
        .accessibilityIdentifier("workspace.runtime-navigation")
    }

    private var serviceLabel: String {
        guard let dashboard = model.localRuntimeDashboard else {
            return copy("shell.runtime.service.unavailable")
        }
        return CapsuleCopy.formatted(
            "shell.runtime.service.format",
            locale: locale,
            dashboard.service.rawValue
        )
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
