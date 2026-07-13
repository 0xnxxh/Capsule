import SwiftUI

struct CapsuleBrandMark: View {
    @Environment(\.capsuleTheme) private var theme

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 320, size.height / 180)
            let origin = CGPoint(
                x: (size.width - (320 * scale)) / 2,
                y: (size.height - (180 * scale)) / 2
            )

            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(
                    x: origin.x + (x * scale),
                    y: origin.y + (y * scale)
                )
            }

            var capsule = Path()
            capsule.move(to: point(244, 35))
            capsule.addLine(to: point(130, 35))
            capsule.addCurve(
                to: point(54, 99),
                control1: point(83, 35),
                control2: point(54, 61)
            )
            capsule.addCurve(
                to: point(130, 163),
                control1: point(54, 137),
                control2: point(83, 163)
            )
            capsule.addLine(to: point(234, 163))
            capsule.addLine(to: point(258, 141))
            context.stroke(
                capsule,
                with: .color(theme.palette.accent.color),
                style: StrokeStyle(
                    lineWidth: 28 * scale,
                    lineCap: .butt,
                    lineJoin: .round
                )
            )

            let resource = CGRect(
                x: origin.x + (106 * scale),
                y: origin.y + (74 * scale),
                width: 48 * scale,
                height: 48 * scale
            )
            context.fill(
                Path(
                    roundedRect: resource,
                    cornerRadius: 12 * scale
                ),
                with: .color(theme.palette.accent.color)
            )

            var wink = Path()
            wink.move(to: point(203, 91))
            wink.addCurve(
                to: point(245, 91),
                control1: point(215, 79),
                control2: point(233, 79)
            )
            context.stroke(
                wink,
                with: .color(theme.palette.primaryText.color),
                style: StrokeStyle(
                    lineWidth: 14 * scale,
                    lineCap: .round
                )
            )
        }
        .aspectRatio(16 / 9, contentMode: .fit)
    }
}
