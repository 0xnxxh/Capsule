import SwiftUI

enum CapsuleSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum CapsuleRadius {
    static let compact: CGFloat = 4
    static let control: CGFloat = 6
    static let panel: CGFloat = 8
    static let overlay: CGFloat = 10
}

enum CapsuleSize {
    static let controlHeight: CGFloat = 36
    static let navigationRowHeight: CGFloat = 40
    static let tableRowHeight: CGFloat = 42
    static let pagePadding: CGFloat = 20
    static let narrowPagePadding: CGFloat = 12
}

enum CapsuleTypography {
    static let pageTitle = Font.system(.title2, design: .default).weight(.semibold)
    static let sectionTitle = Font.system(.headline, design: .default).weight(.semibold)
    static let body = Font.system(.body, design: .default)
    static let label = Font.system(.callout, design: .default).weight(.medium)
    static let caption = Font.system(.caption, design: .default)
    static let metadata = Font.system(.caption2, design: .default)
    static let mono = Font.system(.body, design: .monospaced)
}
