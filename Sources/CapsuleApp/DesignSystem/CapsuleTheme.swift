import SwiftUI

struct CapsuleColorValue: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(
        _ red: Double,
        _ green: Double,
        _ blue: Double,
        alpha: Double = 1
    ) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            Double((hex >> 16) & 0xFF) / 255,
            Double((hex >> 8) & 0xFF) / 255,
            Double(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    var color: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }

    var cssHex: String {
        String(
            format: "#%02X%02X%02X",
            Int((red * 255).rounded()),
            Int((green * 255).rounded()),
            Int((blue * 255).rounded())
        )
    }

}

struct CapsulePalette: Equatable, Sendable {
    let appBackground: CapsuleColorValue
    let sidebarBackground: CapsuleColorValue
    let railBackground: CapsuleColorValue
    let mainBackground: CapsuleColorValue
    let panelBackground: CapsuleColorValue
    let raisedBackground: CapsuleColorValue
    let hoverBackground: CapsuleColorValue
    let subtleBorder: CapsuleColorValue
    let defaultBorder: CapsuleColorValue
    let primaryText: CapsuleColorValue
    let secondaryText: CapsuleColorValue
    let tertiaryText: CapsuleColorValue
    let disabledText: CapsuleColorValue
    let accent: CapsuleColorValue
    let warning: CapsuleColorValue
    let danger: CapsuleColorValue
    let info: CapsuleColorValue
    let focus: CapsuleColorValue
    let selection: CapsuleColorValue

    static let dark = CapsulePalette(
        appBackground: .init(hex: 0x0B0F13),
        sidebarBackground: .init(hex: 0x0D1116),
        railBackground: .init(hex: 0x10151B),
        mainBackground: .init(hex: 0x0E1319),
        panelBackground: .init(hex: 0x121922),
        raisedBackground: .init(hex: 0x161E28),
        hoverBackground: .init(hex: 0x19222D),
        subtleBorder: .init(hex: 0x202933),
        defaultBorder: .init(hex: 0x2A3541),
        primaryText: .init(hex: 0xEEF3F1),
        secondaryText: .init(hex: 0x9BA8AA),
        tertiaryText: .init(hex: 0x829095),
        disabledText: .init(hex: 0x667178),
        accent: .init(hex: 0x69C4A3),
        warning: .init(hex: 0xE3AD64),
        danger: .init(hex: 0xE97676),
        info: .init(hex: 0x79A9D8),
        focus: .init(hex: 0x8BBFEF),
        selection: .init(hex: 0x203A35)
    )

    static let light = CapsulePalette(
        appBackground: .init(hex: 0xE7EBE9),
        sidebarBackground: .init(hex: 0xECEFED),
        railBackground: .init(hex: 0xF3F5F3),
        mainBackground: .init(hex: 0xF7F8F6),
        panelBackground: .init(hex: 0xFFFFFF),
        raisedBackground: .init(hex: 0xFAFBF9),
        hoverBackground: .init(hex: 0xE9EEEB),
        subtleBorder: .init(hex: 0xDFE4E1),
        defaultBorder: .init(hex: 0xD2DAD6),
        primaryText: .init(hex: 0x17221E),
        secondaryText: .init(hex: 0x52615B),
        tertiaryText: .init(hex: 0x66736E),
        disabledText: .init(hex: 0x89928E),
        accent: .init(hex: 0x267A60),
        warning: .init(hex: 0x9E631A),
        danger: .init(hex: 0xB43D46),
        info: .init(hex: 0x356F9F),
        focus: .init(hex: 0x176FA6),
        selection: .init(hex: 0xDDEAE4)
    )

    static let darkHighContrast = dark.withHighContrast(
        border: .init(hex: 0x55616C),
        secondary: .init(hex: 0xC5CECC)
    )
    static let lightHighContrast = light.withHighContrast(
        border: .init(hex: 0x66736E),
        secondary: .init(hex: 0x34413C)
    )

    private func withHighContrast(
        border: CapsuleColorValue,
        secondary: CapsuleColorValue
    ) -> CapsulePalette {
        CapsulePalette(
            appBackground: appBackground,
            sidebarBackground: sidebarBackground,
            railBackground: railBackground,
            mainBackground: mainBackground,
            panelBackground: panelBackground,
            raisedBackground: raisedBackground,
            hoverBackground: hoverBackground,
            subtleBorder: border,
            defaultBorder: border,
            primaryText: primaryText,
            secondaryText: secondary,
            tertiaryText: secondary,
            disabledText: disabledText,
            accent: accent,
            warning: warning,
            danger: danger,
            info: info,
            focus: focus,
            selection: selection
        )
    }

    static func resolve(
        colorScheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> CapsulePalette {
        switch (colorScheme, contrast) {
        case (.dark, .increased): .darkHighContrast
        case (.dark, _): .dark
        case (_, .increased): .lightHighContrast
        default: .light
        }
    }
}

struct CapsuleTheme: Equatable, Sendable {
    let palette: CapsulePalette
}

enum TerminalTheme: String, Equatable, Sendable {
    case light
    case dark

    init(colorScheme: ColorScheme) {
        self = colorScheme == .dark ? .dark : .light
    }

    var payload: TerminalThemePayload {
        switch self {
        case .dark:
            TerminalThemePayload(
                mode: rawValue,
                background: CapsulePalette.dark.appBackground.cssHex,
                foreground: CapsulePalette.dark.primaryText.cssHex,
                cursor: CapsulePalette.dark.focus.cssHex,
                selectionBackground: CapsulePalette.dark.selection.cssHex,
                black: "#1B222B",
                red: "#E97676",
                green: "#69C4A3",
                yellow: "#E3AD64",
                blue: "#79A9D8",
                magenta: "#B69BE8",
                cyan: "#66C7D5",
                white: "#DCE5E2",
                brightBlack: "#667178",
                brightRed: "#FF9393",
                brightGreen: "#8BD9B9",
                brightYellow: "#F2C985",
                brightBlue: "#9FC7EA",
                brightMagenta: "#CFB9F5",
                brightCyan: "#8DDDE6",
                brightWhite: "#F7FAF9"
            )
        case .light:
            TerminalThemePayload(
                mode: rawValue,
                background: CapsulePalette.light.mainBackground.cssHex,
                foreground: CapsulePalette.light.primaryText.cssHex,
                cursor: CapsulePalette.light.focus.cssHex,
                selectionBackground: CapsulePalette.light.selection.cssHex,
                black: "#17221E",
                red: "#B43D46",
                green: "#267A60",
                yellow: "#9E631A",
                blue: "#356F9F",
                magenta: "#7650A8",
                cyan: "#287984",
                white: "#DCE3DF",
                brightBlack: "#66736E",
                brightRed: "#D15E66",
                brightGreen: "#3E9276",
                brightYellow: "#B97A2E",
                brightBlue: "#5488B2",
                brightMagenta: "#8E6ABD",
                brightCyan: "#47919A",
                brightWhite: "#FFFFFF"
            )
        }
    }
}

struct TerminalThemePayload: Equatable, Sendable {
    let mode: String
    let background: String
    let foreground: String
    let cursor: String
    let selectionBackground: String
    let black: String
    let red: String
    let green: String
    let yellow: String
    let blue: String
    let magenta: String
    let cyan: String
    let white: String
    let brightBlack: String
    let brightRed: String
    let brightGreen: String
    let brightYellow: String
    let brightBlue: String
    let brightMagenta: String
    let brightCyan: String
    let brightWhite: String

    var bridgeValue: [String: String] {
        [
            "mode": mode,
            "background": background,
            "foreground": foreground,
            "cursor": cursor,
            "selectionBackground": selectionBackground,
            "black": black,
            "red": red,
            "green": green,
            "yellow": yellow,
            "blue": blue,
            "magenta": magenta,
            "cyan": cyan,
            "white": white,
            "brightBlack": brightBlack,
            "brightRed": brightRed,
            "brightGreen": brightGreen,
            "brightYellow": brightYellow,
            "brightBlue": brightBlue,
            "brightMagenta": brightMagenta,
            "brightCyan": brightCyan,
            "brightWhite": brightWhite
        ]
    }
}

private struct CapsuleThemeKey: EnvironmentKey {
    static let defaultValue = CapsuleTheme(palette: .dark)
}

extension EnvironmentValues {
    var capsuleTheme: CapsuleTheme {
        get { self[CapsuleThemeKey.self] }
        set { self[CapsuleThemeKey.self] = newValue }
    }
}

struct CapsuleThemeHost<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .environment(
                \.capsuleTheme,
                CapsuleTheme(
                    palette: .resolve(
                        colorScheme: colorScheme,
                        contrast: contrast
                    )
                )
            )
    }
}
