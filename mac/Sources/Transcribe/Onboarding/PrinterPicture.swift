// grid: boards
import SwiftUI

// The summary printer of step 7's picture (ReadyPicture.swift), on the right of the display: its page and its paper. Its unit, slot and
// lamp are drawn with the rig's.

/// The printed page, `out` 0…1 of the way up out of the slot: in, a 4 pt edge of it shows. No real text on it, a title and three lines.
struct PrinterPage: View {
    let out: Double
    /// How far it comes up.
    private static let travel: CGFloat = 68

    var body: some View {
        Canvas { context, size in
            let page = CGRect(origin: .zero, size: size)
            let shape = UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2, style: .circular).path(in: page)
            context.fill(shape, with: .linearGradient(Gradient(colors: [Ink.page0, Ink.page1]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.drawLayer { inside in
                inside.clip(to: shape)
                inside.insets([.inset(0, 0, 0, 0.5, Ink.pageEdge), .inset(0, -6, 6, -4, Ink.pageFoot)], in: page,
                              corners: Corners(topLeading: 2 / 0.7, topTrailing: 2 / 0.7, bottomTrailing: 0, bottomLeading: 0))
            }
            func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: height / 2, style: .circular), with: .color(color))
            }
            bar(10, 10, 44, 3, Ink.pageTitle)
            for (y, width) in [(20.0, 58.0), (28, 50), (36, 36)] {
                bar(10, y, 3, 3, Ink.pageBullet)
                bar(17, y + 0.5, width, 2, Ink.pageLine)
            }
        }
        .offset(y: Self.travel * (1 - out))
        .frame(width: Rig.page.width, height: Rig.page.height)
        .clipped()
        .offset(x: Rig.page.minX, y: Rig.page.minY)
    }
}

/// The paper roll behind the printer's glass, a core at each end.
enum PaperRoll {
    static func draw(_ context: GraphicsContext, in roll: CGRect) {
        let paper = Gradient(stops: [.init(color: Ink.roll0, location: 0), .init(color: Ink.roll1, location: 0.3), .init(color: Ink.roll2, location: 0.42),
                                     .init(color: Ink.roll3, location: 0.72), .init(color: Ink.roll4, location: 1)])
        context.fill(Path(roundedRect: roll, cornerRadius: roll.height / 2, style: .circular),
                     with: .linearGradient(paper, startPoint: CGPoint(x: 0, y: roll.minY), endPoint: CGPoint(x: 0, y: roll.maxY)))
        for x in [roll.minX - 6, roll.maxX - 6] {
            let core = CGRect(x: x, y: roll.minY + 9, width: 12, height: 12)
            // CSS's farthest corner from 40 % 35 %.
            context.fill(Path(ellipseIn: core), with: .radialGradient(Gradient(colors: [Ink.rollCore0, Ink.rollCore1]),
                                                                      center: CGPoint(x: core.minX + 4.8, y: core.minY + 4.2), startRadius: 0, endRadius: 10.61))
        }
    }
}

private typealias Ink = Instrument.Onboarding.Rig
