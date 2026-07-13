import SwiftUI

enum CapsuleButtonRole {
    case primary
    case secondary
    case danger
}

struct CapsuleButtonStyle: ButtonStyle {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let role: CapsuleButtonRole

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(CapsuleTypography.label)
            .foregroundStyle(foreground)
            .padding(.horizontal, CapsuleSpacing.md)
            .frame(minHeight: CapsuleSize.controlHeight)
            .background(background(configuration: configuration))
            .overlay {
                RoundedRectangle(cornerRadius: CapsuleRadius.control)
                    .stroke(border, lineWidth: 1)
            }
            .clipShape(
                RoundedRectangle(cornerRadius: CapsuleRadius.control)
            )
            .contentShape(Rectangle())
            .scaleEffect(
                configuration.isPressed && !reduceMotion ? 0.98 : 1
            )
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.1),
                value: configuration.isPressed
            )
    }

    private var foreground: Color {
        guard isEnabled else { return theme.palette.disabledText.color }
        return switch role {
        case .primary: theme.palette.appBackground.color
        case .secondary: theme.palette.primaryText.color
        case .danger: theme.palette.danger.color
        }
    }

    private var border: Color {
        guard isEnabled else { return theme.palette.subtleBorder.color }
        return switch role {
        case .primary: theme.palette.accent.color
        case .secondary: theme.palette.defaultBorder.color
        case .danger: theme.palette.danger.color
        }
    }

    private func background(configuration: Configuration) -> Color {
        guard isEnabled else { return theme.palette.raisedBackground.color }
        if configuration.isPressed { return theme.palette.hoverBackground.color }
        return switch role {
        case .primary: theme.palette.accent.color
        case .secondary, .danger: theme.palette.raisedBackground.color
        }
    }
}

extension ButtonStyle where Self == CapsuleButtonStyle {
    static var capsulePrimary: CapsuleButtonStyle {
        CapsuleButtonStyle(role: .primary)
    }

    static var capsuleSecondary: CapsuleButtonStyle {
        CapsuleButtonStyle(role: .secondary)
    }

    static var capsuleDanger: CapsuleButtonStyle {
        CapsuleButtonStyle(role: .danger)
    }
}

struct CapsuleIconButton: View {
    @Environment(\.capsuleTheme) private var theme

    let symbol: String
    let label: String
    let help: String
    let identifier: String
    var isSelected = false
    var isDanger = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(
                    width: CapsuleSize.controlHeight,
                    height: CapsuleSize.controlHeight
                )
                .contentShape(
                    RoundedRectangle(cornerRadius: CapsuleRadius.control)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(
            isDanger
                ? theme.palette.danger.color
                : theme.palette.primaryText.color
        )
        .background(
            isSelected
                ? theme.palette.selection.color
                : theme.palette.raisedBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
                .stroke(
                    isSelected
                        ? theme.palette.accent.color
                        : theme.palette.defaultBorder.color
                )
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .help(help)
    }
}

struct CapsuleField<Content: View>: View {
    @Environment(\.capsuleTheme) private var theme
    @FocusState private var isFocused: Bool

    let label: String
    let hint: String?
    let error: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Text(label)
                .font(CapsuleTypography.label)
                .foregroundStyle(theme.palette.primaryText.color)
            content()
                .textFieldStyle(.plain)
                .focused($isFocused)
                .padding(.horizontal, CapsuleSpacing.sm)
                .frame(minHeight: CapsuleSize.controlHeight)
                .background(
                    theme.palette.raisedBackground.color,
                    in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: CapsuleRadius.control)
                        .stroke(
                            fieldBorder
                        )
                }
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.danger.color)
            } else if let hint {
                Text(hint)
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        }
    }

    private var fieldBorder: Color {
        if error != nil { return theme.palette.danger.color }
        if isFocused { return theme.palette.focus.color }
        return theme.palette.defaultBorder.color
    }
}

struct CapsuleSearchField: View {
    @Environment(\.capsuleTheme) private var theme

    let label: String
    let placeholder: String
    @Binding var text: String
    let identifier: String
    var clearLabel: String? = nil

    var body: some View {
        HStack(spacing: CapsuleSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.palette.secondaryText.color)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .accessibilityIdentifier(identifier)
            if !text.isEmpty, let clearLabel {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clearLabel)
            }
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .frame(
            maxWidth: .infinity,
            minHeight: CapsuleSize.controlHeight,
            maxHeight: CapsuleSize.controlHeight
        )
        .background(
            theme.palette.raisedBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
                .stroke(theme.palette.defaultBorder.color)
        }
        .accessibilityLabel(label)
    }
}

struct CapsuleSelect<Value: Hashable>: View {
    @Environment(\.capsuleTheme) private var theme

    let label: String
    @Binding var selection: Value
    let options: [Value]
    let optionLabel: (Value) -> String

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { value in
                Button {
                    selection = value
                } label: {
                    if selection == value {
                        Label(optionLabel(value), systemImage: "checkmark")
                    } else {
                        Text(optionLabel(value))
                    }
                }
            }
        } label: {
            Text(optionLabel(selection))
                .font(CapsuleTypography.body)
                .foregroundStyle(theme.palette.primaryText.color)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .padding(.horizontal, CapsuleSpacing.sm)
        .frame(
            maxWidth: .infinity,
            minHeight: CapsuleSize.controlHeight,
            maxHeight: CapsuleSize.controlHeight,
            alignment: .leading
        )
        .background(
            theme.palette.raisedBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
                .stroke(theme.palette.defaultBorder.color)
        }
        .overlay(alignment: .trailing) {
            Image(systemName: "chevron.up.chevron.down")
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.primaryText.color)
                .padding(.trailing, CapsuleSpacing.sm)
                .allowsHitTesting(false)
        }
        .contentShape(
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .accessibilityLabel(label)
    }
}

struct CapsuleSelectField<Value: Hashable>: View {
    @Environment(\.capsuleTheme) private var theme

    let label: String
    @Binding var selection: Value
    let options: [Value]
    let optionLabel: (Value) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Text(label)
                .font(CapsuleTypography.label)
                .foregroundStyle(theme.palette.primaryText.color)
            CapsuleSelect(
                label: label,
                selection: $selection,
                options: options,
                optionLabel: optionLabel
            )
        }
    }
}

struct CapsuleSegmentedControl<Value: Hashable & CaseIterable>: View
where Value.AllCases: RandomAccessCollection {
    @Environment(\.capsuleTheme) private var theme

    let values: Value.AllCases
    @Binding var selection: Value
    let label: (Value) -> String
    let symbol: (Value) -> String?

    init(
        selection: Binding<Value>,
        label: @escaping (Value) -> String,
        symbol: @escaping (Value) -> String? = { _ in nil }
    ) {
        values = Value.allCases
        _selection = selection
        self.label = label
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: CapsuleSpacing.xxs) {
            ForEach(Array(values), id: \.self) { value in
                Button {
                    selection = value
                } label: {
                    HStack(spacing: CapsuleSpacing.xs) {
                        if let symbol = symbol(value) {
                            Image(systemName: symbol)
                        }
                        Text(label(value))
                    }
                    .font(CapsuleTypography.label)
                    .foregroundStyle(
                        selection == value
                            ? theme.palette.primaryText.color
                            : theme.palette.secondaryText.color
                    )
                    .padding(.horizontal, CapsuleSpacing.sm)
                    .frame(minHeight: CapsuleSize.controlHeight - 4)
                    .background(
                        selection == value
                            ? theme.palette.selection.color
                            : .clear,
                        in: RoundedRectangle(
                            cornerRadius: CapsuleRadius.compact
                        )
                    )
                    .contentShape(
                        RoundedRectangle(cornerRadius: CapsuleRadius.compact)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(
                    selection == value ? .isSelected : []
                )
            }
        }
        .padding(2)
        .background(
            theme.palette.raisedBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
                .stroke(theme.palette.defaultBorder.color)
        }
    }
}

struct CapsuleToggle: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Binding var isOn: Bool
    let label: String
    let detail: String?

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: CapsuleSpacing.md) {
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    Text(label)
                        .font(CapsuleTypography.label)
                        .foregroundStyle(theme.palette.primaryText.color)
                    if let detail {
                        Text(detail)
                            .font(CapsuleTypography.caption)
                            .foregroundStyle(theme.palette.secondaryText.color)
                    }
                }
                Spacer(minLength: CapsuleSpacing.md)
                CapsuleToggleIndicator(isOn: isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(
            isOn
                ? CapsuleCopy.localized("common.on", locale: locale)
                : CapsuleCopy.localized("common.off", locale: locale)
        )
        .accessibilityAddTraits(.isButton)
    }
}

private struct CapsuleToggleIndicator: View {
    @Environment(\.capsuleTheme) private var theme
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(
                isOn
                    ? theme.palette.accent.color
                    : theme.palette.raisedBackground.color
            )
            .frame(width: 36, height: 20)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(
                        isOn
                            ? theme.palette.appBackground.color
                            : theme.palette.secondaryText.color
                    )
                    .frame(width: 14, height: 14)
                    .padding(3)
            }
            .overlay {
                Capsule()
                    .stroke(theme.palette.defaultBorder.color)
            }
    }
}
